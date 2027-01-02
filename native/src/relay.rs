//! Connections to relays, and from other programs on this computer to a relay in this one. Each is a WebSocket with a
//! number, and what happens on all of them comes out of one queue. When to connect again is up to the program.
//!
//! An event is `[kind: u8][line: u64][payload]`, little endian.

use crate::{ERR_INTERNAL, ERR_NETWORK, Failure, job, reply, slice, utf8};
use futures_util::{SinkExt, StreamExt};
use std::collections::HashMap;
use std::pin::Pin;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, LazyLock, Mutex, MutexGuard};
use std::task::{Context, Poll};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::io::{AsyncRead, AsyncWrite, ReadBuf};
use tokio::net::{TcpListener, TcpStream, lookup_host};
use tokio::sync::{Mutex as Turn, OwnedSemaphorePermit, Semaphore, mpsc};
use tokio::task::{AbortHandle, JoinSet};
use tokio::time::{interval, sleep, timeout};
use tokio_tungstenite::tungstenite::client::IntoClientRequest;
use tokio_tungstenite::tungstenite::handshake::server::{ErrorResponse, Request, Response};
use tokio_tungstenite::tungstenite::http::HeaderValue;
use tokio_tungstenite::tungstenite::protocol::frame::CloseFrame;
use tokio_tungstenite::tungstenite::protocol::WebSocketConfig;
use tokio_tungstenite::tungstenite::{Bytes, Error, Message};
use tokio_tungstenite::{WebSocketStream, accept_hdr_async_with_config, client_async_tls_with_config};

const OPENED: u8 = 1;
const FRAME: u8 = 2;
/// With the reason as a u32: a WebSocket's close code, the HTTP status that refused it, or 0 when the network failed.
const ENDED: u8 = 3;
const POKED: u8 = 4;
/// Somebody on this computer connected. The payload is the path that it asked for, a space, and the names of its
/// protocols.
const CAME: u8 = 5;

/// Where the numbers of connections from others begin, far above those of the program.
const OTHERS: u64 = 1 << 62;

/// Milliseconds: how often a connection is pinged, and when a quiet one counts as dead.
const BEAT: u64 = 30_000;
const DEAD: u64 = 45_000;
const MAX_MESSAGE: usize = 4 << 20;
/// How many bytes of messages wait for the program. Nothing more is read while there are as many.
const MAX_WAITING: usize = 64 << 20;
/// What an event takes beside its message, about.
const OVERHEAD: usize = 64;

/// The clock on the wall, which goes on while the computer sleeps, so that a connection from before counts as dead.
fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_millis() as u64)
}

fn offline(message: impl Into<String>) -> Failure {
    Failure::new(ERR_NETWORK, message)
}

/// When bytes last moved. What is written only counts while a message is on its way, because a dead link takes pings.
#[derive(Default)]
struct Pulse {
    heard: AtomicU64,
    is_sending: AtomicBool,
}

struct Watched {
    stream: TcpStream,
    pulse: Arc<Pulse>,
}

impl AsyncRead for Watched {
    fn poll_read(mut self: Pin<&mut Self>, cx: &mut Context<'_>, buf: &mut ReadBuf<'_>) -> Poll<std::io::Result<()>> {
        let before = buf.filled().len();
        let done = Pin::new(&mut self.stream).poll_read(cx, buf);
        if buf.filled().len() > before {
            self.pulse.heard.store(now(), Relaxed);
        }
        done
    }
}

impl AsyncWrite for Watched {
    fn poll_write(mut self: Pin<&mut Self>, cx: &mut Context<'_>, buf: &[u8]) -> Poll<std::io::Result<usize>> {
        let done = Pin::new(&mut self.stream).poll_write(cx, buf);
        if matches!(done, Poll::Ready(Ok(_))) && self.pulse.is_sending.load(Relaxed) {
            self.pulse.heard.store(now(), Relaxed);
        }
        done
    }
    fn poll_flush(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
        Pin::new(&mut self.stream).poll_flush(cx)
    }
    fn poll_shutdown(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
        Pin::new(&mut self.stream).poll_shutdown(cx)
    }
}

/// Tries the addresses of a host a moment apart, so that one that leads nowhere holds up nothing.
async fn connect(host: &str, port: u16) -> Result<TcpStream, Failure> {
    let found = lookup_host((host, port)).await.map_err(|e| offline(e.to_string()))?;
    let mut tries = JoinSet::new();
    for (i, address) in found.enumerate() {
        tries.spawn(async move {
            sleep(Duration::from_millis(250 * i as u64)).await;
            TcpStream::connect(address).await
        });
    }
    let mut last = offline("no address");
    while let Some(done) = tries.join_next().await {
        match done {
            Ok(Ok(stream)) => return Ok(stream),
            Ok(Err(e)) => last = offline(e.to_string()),
            Err(e) => last = offline(e.to_string()),
        }
    }
    Err(last)
}

struct Line {
    out: mpsc::UnboundedSender<Message>,
    task: AbortHandle,
}

/// An event, and the room that it takes until the program has it.
type Waiting = (Vec<u8>, Option<OwnedSemaphorePermit>);

struct Queue {
    put: mpsc::UnboundedSender<Waiting>,
    take: Turn<mpsc::UnboundedReceiver<Waiting>>,
    room: Arc<Semaphore>,
}

static LINES: LazyLock<Mutex<HashMap<u64, Line>>> = LazyLock::new(Default::default);
static QUEUE: LazyLock<Queue> = LazyLock::new(|| {
    let (put, take) = mpsc::unbounded_channel();
    Queue { put, take: Turn::new(take), room: Arc::new(Semaphore::new(MAX_WAITING)) }
});

fn lines() -> MutexGuard<'static, HashMap<u64, Line>> {
    LINES.lock().unwrap_or_else(|e| e.into_inner())
}

fn tell(kind: u8, line: u64, payload: &[u8]) {
    put(kind, line, payload, None);
}

fn put(kind: u8, line: u64, payload: &[u8], room: Option<OwnedSemaphorePermit>) {
    let _ = QUEUE.put.send(([&[kind][..], &line.to_le_bytes(), payload].concat(), room));
}

/// Connects, and answers why the connection ended.
async fn run(line: u64, address: String, protocols: String, orders: mpsc::UnboundedReceiver<Message>) -> u32 {
    let Ok(mut request) = address.into_client_request() else { return 0 };
    let Ok(names) = HeaderValue::from_str(&protocols) else { return 0 };
    request.headers_mut().insert("sec-websocket-protocol", names);
    let uri = request.uri();
    let port = uri.port_u16().unwrap_or(if uri.scheme_str() == Some("wss") { 443 } else { 80 });
    let Some(host) = uri.host().map(|host| host.trim_matches(['[', ']']).to_owned()) else { return 0 };
    let pulse = Arc::new(Pulse::default());
    let opening = async {
        let stream = connect(&host, port).await.map_err(|_| 0u32)?;
        let _ = stream.set_nodelay(true);
        let watched = Watched { stream, pulse: pulse.clone() };
        match client_async_tls_with_config(request, watched, Some(config()), None).await {
            Ok((socket, _)) => Ok(socket),
            Err(Error::Http(answer)) => Err(answer.status().as_u16().into()),
            Err(_) => Err(0),
        }
    };
    match timeout(Duration::from_secs(15), opening).await {
        Ok(Ok(socket)) => {
            tell(OPENED, line, &[]);
            // The relay sees when it answered a text, and not when it answered a real ping. So it knows who is still there.
            talk(line, socket, Message::text("ping"), pulse, orders).await
        }
        Ok(Err(why)) => why,
        Err(_) => 0,
    }
}

fn config() -> WebSocketConfig {
    WebSocketConfig::default().max_message_size(Some(MAX_MESSAGE)).max_frame_size(Some(MAX_MESSAGE))
}

/// Passes messages both ways until the connection ends, and answers why it did. `ping` is what it pings with.
async fn talk<S: AsyncRead + AsyncWrite + Unpin>(line: u64, socket: WebSocketStream<S>, ping: Message, pulse: Arc<Pulse>, mut orders: mpsc::UnboundedReceiver<Message>) -> u32 {
    let (mut sink, mut source) = socket.split();
    pulse.heard.store(now(), Relaxed);

    let mut beat = interval(Duration::from_secs(5));
    let (pings, mut pinged) = mpsc::unbounded_channel::<Message>();
    let writing = async {
        loop {
            let message = tokio::select! {
                Some(message) = orders.recv() => message,
                Some(ping) = pinged.recv() => ping,
                else => return 0,
            };
            pulse.is_sending.store(message.is_binary(), Relaxed);
            let sent = sink.send(message).await;
            pulse.is_sending.store(false, Relaxed);
            if sent.is_err() {
                // Reading says why, if the relay said so.
                std::future::pending::<()>().await;
            }
        }
    };
    let reading = async {
        loop {
            match source.next().await {
                Some(Ok(Message::Binary(data))) => {
                    let room = QUEUE.room.clone().acquire_many_owned((data.len() + OVERHEAD) as u32).await.ok();
                    put(FRAME, line, &data, room);
                }
                // A browser cannot send a real one.
                Some(Ok(Message::Text(text))) if text.as_str() == "ping" => {
                    let _ = pings.send(Message::text("pong"));
                }
                Some(Ok(Message::Close(frame))) => return frame.map_or(0, |frame| u16::from(frame.code).into()),
                Some(Ok(_)) => {}
                Some(Err(_)) | None => return 0,
            }
        }
    };
    let watching = async {
        let mut pinged_at = 0;
        loop {
            beat.tick().await;
            let now = now();
            if now.saturating_sub(pulse.heard.load(Relaxed)) >= DEAD {
                return 0;
            }
            if now.abs_diff(pinged_at) >= BEAT {
                pinged_at = now;
                let _ = pings.send(ping.clone());
            }
        }
    };
    tokio::select! {
        why = writing => why,
        why = reading => why,
        why = watching => why,
    }
}

/// Takes in one that connected to this computer's relay.
async fn greet(line: u64, stream: TcpStream, orders: mpsc::UnboundedReceiver<Message>) -> Option<u32> {
    let _ = stream.set_nodelay(true);
    let pulse = Arc::new(Pulse::default());
    let mut asked = String::new();
    let read = |request: &Request, mut answer: Response| -> Result<Response, ErrorResponse> {
        let names = request.headers().get("sec-websocket-protocol").and_then(|names| names.to_str().ok()).unwrap_or_default();
        asked = format!("{} {names}", request.uri().path());
        if let Some(first) = names.split(',').next().and_then(|first| HeaderValue::from_str(first.trim()).ok()) {
            answer.headers_mut().insert("sec-websocket-protocol", first);
        }
        Ok(answer)
    };
    let watched = Watched { stream, pulse: pulse.clone() };
    let socket = timeout(Duration::from_secs(5), accept_hdr_async_with_config(watched, read, Some(config()))).await.ok()?.ok()?;
    tell(CAME, line, asked.as_bytes());
    Some(talk(line, socket, Message::Ping(Bytes::new()), pulse, orders).await)
}

/// Listens on `port` of this computer alone, until the program ends.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_line_listen(port: u32) -> u64 {
    reply(|| {
        let failed = |e: std::io::Error| offline(e.to_string());
        let listener = std::net::TcpListener::bind(("127.0.0.1", port as u16)).map_err(failed)?;
        listener.set_nonblocking(true).map_err(failed)?;
        job::spawn(async move {
            let Ok(listener) = TcpListener::from_std(listener) else { return };
            let mut last = OTHERS;
            loop {
                let Ok((stream, _)) = listener.accept().await else {
                    sleep(Duration::from_millis(100)).await;
                    continue;
                };
                last += 1;
                let line = last;
                begin(line, |orders| async move { greet(line, stream, orders).await });
            }
        });
        Ok(Vec::new())
    })
}

/// Runs a connection as `line`. One that answers why it ended says so to the program.
fn begin<F: Future<Output = Option<u32>> + Send + 'static>(line: u64, work: impl FnOnce(mpsc::UnboundedReceiver<Message>) -> F) {
    let (out, orders) = mpsc::unbounded_channel();
    let work = work(orders);
    // It is known before it can end.
    let mut all = lines();
    let task = job::spawn(async move {
        let why = work.await;
        lines().remove(&line);
        if let Some(why) = why {
            tell(ENDED, line, &why.to_le_bytes());
        }
    });
    all.insert(line, Line { out, task });
}

/// Starts to connect as `line`, in place of one with that number. `protocols` are the names that the WebSocket asks for.
///
/// # Safety
/// Both pointers must be readable for their lengths.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_line_open(line: u64, url: *const u8, url_len: usize, protocols: *const u8, protocols_len: usize) -> u64 {
    let (url, protocols) = unsafe { (slice(url, url_len), slice(protocols, protocols_len)) };
    reply(|| {
        let (url, protocols) = (utf8(url)?.replacen("http", "ws", 1), utf8(protocols)?.to_owned());
        inkan_line_end(line);
        begin(line, |orders| async move { Some(run(line, url, protocols, orders).await) });
        Ok(Vec::new())
    })
}

/// # Safety
/// `data` must be readable for `len`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_line_send(line: u64, data: *const u8, len: usize) {
    let data = unsafe { slice(data, len) };
    if let Some(line) = lines().get(&line) {
        let _ = line.out.send(Message::binary(data.to_vec()));
    }
}

/// Tells the other side why, and ends the connection with its next event.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_line_shut(line: u64, why: u32) {
    if let Some(line) = lines().get(&line) {
        let _ = line.out.send(Message::Close(Some(CloseFrame { code: (why as u16).into(), reason: "".into() })));
    }
}

/// Ends a connection without an event.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_line_end(line: u64) {
    if let Some(line) = lines().remove(&line) {
        line.task.abort();
    }
}

/// Wakes whoever waits for an event.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_line_poke() {
    tell(POKED, 0, &[]);
}

/// Starts a wait for the next event, for `ms` at most. Then its answer is empty. See `job::start`.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_line_next(ms: u64) -> u64 {
    reply(|| {
        job::start(async move {
            let mut take = QUEUE.take.lock().await;
            match timeout(Duration::from_millis(ms), take.recv()).await {
                Ok(Some((event, _))) => Ok(event),
                Ok(None) => Err(Failure::new(ERR_INTERNAL, "the queue ended")),
                Err(_) => Ok(Vec::new()),
            }
        })
    })
}
