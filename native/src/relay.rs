//! Connections to relays. Each is a WebSocket that the program numbers itself, and what happens on all of them comes out
//! of one queue. When to connect again is up to the program.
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
use tokio::net::{TcpStream, lookup_host};
use tokio::sync::{Mutex as Turn, mpsc};
use tokio::task::{AbortHandle, JoinSet};
use tokio::time::{interval, sleep, timeout};
use tokio_tungstenite::client_async_tls_with_config;
use tokio_tungstenite::tungstenite::client::IntoClientRequest;
use tokio_tungstenite::tungstenite::http::HeaderValue;
use tokio_tungstenite::tungstenite::protocol::WebSocketConfig;
use tokio_tungstenite::tungstenite::{Bytes, Error, Message};

const OPENED: u8 = 1;
const FRAME: u8 = 2;
/// With the reason as a u32: a WebSocket's close code, the HTTP status that refused it, or 0 when the network failed.
const ENDED: u8 = 3;
const POKED: u8 = 4;

/// Milliseconds: when a quiet connection is pinged, and when it counts as dead.
const QUIET: u64 = 30_000;
const DEAD: u64 = 45_000;
const MAX_MESSAGE: usize = 4 << 20;

/// The clock on the wall, which goes on while the computer sleeps, so that a connection from before counts as dead.
pub fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_millis() as u64)
}

pub fn offline(message: impl Into<String>) -> Failure {
    Failure::new(ERR_NETWORK, message)
}

/// When bytes last moved. What is written only counts while a message is on its way, because a dead link takes pings.
#[derive(Default)]
pub struct Pulse {
    pub heard: AtomicU64,
    pub is_sending: AtomicBool,
}

pub struct Watched {
    pub stream: TcpStream,
    pub pulse: Arc<Pulse>,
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
pub async fn connect(host: &str, port: u16) -> Result<TcpStream, Failure> {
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

struct Queue {
    put: mpsc::UnboundedSender<Vec<u8>>,
    take: Turn<mpsc::UnboundedReceiver<Vec<u8>>>,
}

static LINES: LazyLock<Mutex<HashMap<u64, Line>>> = LazyLock::new(Default::default);
static QUEUE: LazyLock<Queue> = LazyLock::new(|| {
    let (put, take) = mpsc::unbounded_channel();
    Queue { put, take: Turn::new(take) }
});

fn lines() -> MutexGuard<'static, HashMap<u64, Line>> {
    LINES.lock().unwrap_or_else(|e| e.into_inner())
}

fn tell(kind: u8, line: u64, payload: &[u8]) {
    let _ = QUEUE.put.send([&[kind][..], &line.to_le_bytes(), payload].concat());
}

/// Runs one connection until it ends, and answers why it did.
async fn run(line: u64, address: String, protocols: String, mut orders: mpsc::UnboundedReceiver<Message>) -> u32 {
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
        let config = WebSocketConfig::default().max_message_size(Some(MAX_MESSAGE)).max_frame_size(Some(MAX_MESSAGE));
        let watched = Watched { stream, pulse: pulse.clone() };
        match client_async_tls_with_config(request, watched, Some(config), None).await {
            Ok((socket, _)) => Ok(socket),
            Err(Error::Http(answer)) => Err(answer.status().as_u16().into()),
            Err(_) => Err(0),
        }
    };
    let (mut sink, mut source) = match timeout(Duration::from_secs(15), opening).await {
        Ok(Ok(socket)) => socket.split(),
        Ok(Err(why)) => return why,
        Err(_) => return 0,
    };
    pulse.heard.store(now(), Relaxed);
    tell(OPENED, line, &[]);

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
                Some(Ok(Message::Binary(data))) => tell(FRAME, line, &data),
                Some(Ok(Message::Close(frame))) => return frame.map_or(0, |frame| u16::from(frame.code).into()),
                Some(Ok(_)) => {}
                Some(Err(_)) | None => return 0,
            }
        }
    };
    let watching = async {
        let mut before = 0;
        loop {
            beat.tick().await;
            let heard = pulse.heard.load(Relaxed);
            let quiet = now().saturating_sub(heard);
            if quiet >= DEAD {
                return 0;
            }
            if quiet >= QUIET && before != heard {
                before = heard;
                let _ = pings.send(Message::Ping(Bytes::new()));
            }
        }
    };
    tokio::select! {
        why = writing => why,
        why = reading => why,
        why = watching => why,
    }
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
        let (out, orders) = mpsc::unbounded_channel();
        let task = job::spawn(async move {
            let why = run(line, url, protocols, orders).await;
            lines().remove(&line);
            tell(ENDED, line, &why.to_le_bytes());
        });
        lines().insert(line, Line { out, task });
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
                Ok(Some(event)) => Ok(event),
                Ok(None) => Err(Failure::new(ERR_INTERNAL, "the queue ended")),
                Err(_) => Ok(Vec::new()),
            }
        })
    })
}
