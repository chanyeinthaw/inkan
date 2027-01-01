//! Calls to a primary over one WebSocket for each address, which all callers in this program share. It is opened by
//! the first call, kept alive by pings, and opened again by the next call after it broke.
//!
//! A call is `[id: u32][head length: u32][head as JSON][body]`, and its answer `[id: u32][status: u32][body]`. Numbers
//! are little endian, and answers come in any order.

use crate::{ERR_NETWORK, ERR_TIMEOUT, Failure, Reply, job, reply, slice};
use futures_util::{SinkExt, StreamExt};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::pin::Pin;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, LazyLock, Mutex, MutexGuard};
use std::task::{Context, Poll};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::io::{AsyncRead, AsyncWrite, ReadBuf};
use tokio::net::{TcpStream, lookup_host};
use tokio::sync::{Mutex as Turn, Notify, mpsc, oneshot};
use tokio::task::JoinSet;
use tokio::time::{interval, sleep, timeout};
use tokio_tungstenite::client_async_tls_with_config;
use tokio_tungstenite::tungstenite::client::IntoClientRequest;
use tokio_tungstenite::tungstenite::protocol::WebSocketConfig;
use tokio_tungstenite::tungstenite::{Bytes, Message};

/// Milliseconds: when a quiet link is pinged, when it counts as dead, and how long one stays that nobody uses.
const QUIET: u64 = 15_000;
const DEAD: u64 = 30_000;
const UNUSED: u64 = 60_000;
/// Files come as one message.
const MAX_MESSAGE: usize = 64 << 20;

#[derive(Deserialize)]
struct Call {
    url: String,
    name: String,
    token: String,
    ms: u64,
}

#[derive(Serialize)]
struct Head<'a> {
    call: &'a str,
    token: &'a str,
}

/// The clock on the wall, which goes on while the computer sleeps, so that a link from before counts as quiet.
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

type Answers = HashMap<u32, oneshot::Sender<Bytes>>;

struct Link {
    out: mpsc::UnboundedSender<Message>,
    /// The calls that wait for an answer. None once the link broke.
    waiting: Mutex<Option<Answers>>,
    next: AtomicU32,
    pulse: Arc<Pulse>,
    used: AtomicU64,
    ending: Notify,
}

impl Link {
    fn waiting(&self) -> MutexGuard<'_, Option<Answers>> {
        self.waiting.lock().unwrap_or_else(|e| e.into_inner())
    }
    fn is_open(&self) -> bool {
        self.waiting().is_some()
    }
    fn quiet(&self) -> u64 {
        now().saturating_sub(self.pulse.heard.load(Relaxed))
    }
    /// Fails all calls that wait.
    fn end(&self) {
        *self.waiting() = None;
        self.ending.notify_waiters();
        self.ending.notify_one();
    }
}

/// Forgets a call whose caller gave up.
struct Asked {
    link: Arc<Link>,
    id: u32,
}

impl Drop for Asked {
    fn drop(&mut self) {
        if let Some(waiting) = self.link.waiting().as_mut() {
            waiting.remove(&self.id);
        }
    }
}

type Slot = Arc<Turn<Option<Arc<Link>>>>;

static LINKS: LazyLock<Mutex<HashMap<String, Slot>>> = LazyLock::new(Default::default);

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

async fn open(url: &str) -> Result<Arc<Link>, Failure> {
    let failed = |e: tokio_tungstenite::tungstenite::Error| offline(e.to_string());
    // `http` becomes `ws`, and `https` becomes `wss`.
    let address = format!("{}/socket", url.replacen("http", "ws", 1));
    let request = address.into_client_request().map_err(failed)?;
    let uri = request.uri();
    let port = uri.port_u16().unwrap_or(if uri.scheme_str() == Some("wss") { 443 } else { 80 });
    let host = uri.host().ok_or_else(|| offline("no host"))?.trim_matches(['[', ']']).to_owned();
    let stream = connect(&host, port).await?;
    let _ = stream.set_nodelay(true);
    let pulse = Arc::new(Pulse::default());
    let config = WebSocketConfig::default().max_message_size(Some(MAX_MESSAGE)).max_frame_size(Some(MAX_MESSAGE));
    let watched = Watched { stream, pulse: pulse.clone() };
    let (socket, _) = client_async_tls_with_config(request, watched, Some(config), None).await.map_err(failed)?;
    let (mut sink, mut source) = socket.split();
    let (out, mut orders) = mpsc::unbounded_channel::<Message>();
    pulse.heard.store(now(), Relaxed);
    let link = Arc::new(Link {
        out,
        waiting: Mutex::new(Some(HashMap::new())),
        next: AtomicU32::new(1),
        pulse: pulse.clone(),
        used: AtomicU64::new(now()),
        ending: Notify::new(),
    });

    let writing = async move {
        while let Some(message) = orders.recv().await {
            pulse.is_sending.store(message.is_binary(), Relaxed);
            let sent = sink.send(message).await;
            pulse.is_sending.store(false, Relaxed);
            if sent.is_err() {
                return;
            }
        }
    };
    let reading = {
        let link = link.clone();
        async move {
            while let Some(Ok(message)) = source.next().await {
                let Message::Binary(data) = message else { continue };
                let Some(id) = data.first_chunk().map(|id| u32::from_le_bytes(*id)) else { continue };
                let asked = link.waiting().as_mut().and_then(|waiting| waiting.remove(&id));
                if let Some(asked) = asked {
                    let _ = asked.send(data.slice(4..));
                }
            }
        }
    };
    let watching = {
        let link = link.clone();
        async move {
            let mut beat = interval(Duration::from_secs(5));
            let mut pinged = 0;
            loop {
                beat.tick().await;
                let quiet = link.quiet();
                let is_idle = link.waiting().as_ref().is_none_or(HashMap::is_empty);
                if quiet >= DEAD || (is_idle && now().saturating_sub(link.used.load(Relaxed)) > UNUSED) {
                    return;
                }
                let heard = link.pulse.heard.load(Relaxed);
                if quiet >= QUIET && pinged != heard {
                    pinged = heard;
                    let _ = link.out.send(Message::Ping(Bytes::new()));
                }
            }
        }
    };
    let held = link.clone();
    tokio::spawn(async move {
        tokio::select! {
            _ = writing => {}
            _ = reading => {}
            _ = watching => {}
            _ = held.ending.notified() => {}
        }
        held.end();
    });
    Ok(link)
}

/// The link to an address. One that was quiet, as after sleep, has to show first that it still works.
async fn link_to(url: &str) -> Result<Arc<Link>, Failure> {
    let slot = LINKS.lock().unwrap_or_else(|e| e.into_inner()).entry(url.to_owned()).or_default().clone();
    let mut held = slot.lock().await;
    if let Some(link) = held.as_ref().filter(|link| link.is_open()) {
        link.used.store(now(), Relaxed);
        if link.quiet() < QUIET + 6_000 {
            return Ok(link.clone());
        }
        let before = link.pulse.heard.load(Relaxed);
        let _ = link.out.send(Message::Ping(Bytes::new()));
        for _ in 0..30 {
            sleep(Duration::from_millis(100)).await;
            if link.pulse.heard.load(Relaxed) != before && link.is_open() {
                return Ok(link.clone());
            }
        }
        link.end();
    }
    *held = None;
    let link = timeout(Duration::from_secs(15), open(url)).await.map_err(|_| Failure::new(ERR_TIMEOUT, "connection timed out"))??;
    *held = Some(link.clone());
    Ok(link)
}

/// Answers `[status: u32][body]`.
async fn call(call: Call, body: Vec<u8>) -> Reply {
    let link = link_to(&call.url).await?;
    let id = link.next.fetch_add(1, Relaxed);
    let head = serde_json::to_vec(&Head { call: &call.name, token: &call.token }).map_err(|e| offline(e.to_string()))?;
    let message = [&id.to_le_bytes()[..], &(head.len() as u32).to_le_bytes(), &head, &body].concat();
    let (answer, answered) = oneshot::channel();
    match link.waiting().as_mut() {
        Some(waiting) => waiting.insert(id, answer),
        None => return Err(offline("the connection ended")),
    };
    let asked = Asked { link, id };
    let _ = asked.link.out.send(Message::binary(message));
    let data = timeout(Duration::from_millis(call.ms), answered)
        .await
        .map_err(|_| Failure::new(ERR_TIMEOUT, "no answer came in time"))?
        .map_err(|_| offline("the connection ended"))?;
    asked.link.used.store(now(), Relaxed);
    Ok(data.to_vec())
}

/// Starts a call described by JSON. See `job::start` for the answer.
///
/// # Safety
/// Both pointers must be readable for their lengths.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_call_start(head: *const u8, head_len: usize, body: *const u8, body_len: usize) -> u64 {
    let (head, body) = unsafe { (slice(head, head_len), slice(body, body_len)) };
    reply(|| {
        let asked: Call = serde_json::from_slice(head).map_err(|e| offline(e.to_string()))?;
        job::start(call(asked, body.to_vec()))
    })
}
