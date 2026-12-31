//! The icon of a website, for the server to hand to devices: found on the site's own page, from public
//! addresses only, and shrunk to a small PNG. Hostnames come from entries, which any agent may add, so nothing
//! here may reach a machine that is not on the internet.

use crate::{ERR_NETWORK, Failure, Reply, job, reply, slice, utf8};
use image::{ImageFormat, ImageReader, imageops::FilterType};
use reqwest::dns::{Addrs, Name, Resolve, Resolving};
use reqwest::redirect::Policy;
use reqwest::{Client, Url};
use std::io::Cursor;
use std::net::{IpAddr, SocketAddr};
use std::sync::Arc;
use std::time::Duration;

const PAGE_LIMIT: usize = 300_000;
const ICON_LIMIT: usize = 500_000;
const SIDE: u32 = 64;

fn failed(message: &str) -> Failure {
    Failure::new(ERR_NETWORK, message)
}

/// Addresses that are not the internet's: this machine, this network, and ranges that are for nothing.
fn is_public(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => {
            let o = v4.octets();
            !(v4.is_loopback()
                || v4.is_private()
                || v4.is_link_local()
                || v4.is_broadcast()
                || v4.is_unspecified()
                || v4.is_multicast()
                || o[0] == 0
                || (o[0] == 100 && (64..128).contains(&o[1]))
                || (o[0] == 192 && o[1] == 0 && o[2] == 0)
                || (o[0] == 198 && (18..20).contains(&o[1]))
                || o[0] >= 240)
        }
        IpAddr::V6(v6) => {
            if let Some(v4) = v6.to_ipv4_mapped() {
                return is_public(IpAddr::V4(v4));
            }
            let s = v6.segments();
            !(v6.is_loopback()
                || v6.is_unspecified()
                || v6.is_multicast()
                || (s[0] & 0xfe00) == 0xfc00
                || (s[0] & 0xffc0) == 0xfe80
                || s[0] == 0x2001 && s[1] == 0x0db8
                || s[0] == 0x0064 && s[1] == 0xff9b)
        }
    }
}

/// Looks names up, and only lets public addresses through. The check is on what the name resolves to, which is what
/// is connected to, so a name that points inside gets nothing.
struct PublicOnly;

impl Resolve for PublicOnly {
    fn resolve(&self, name: Name) -> Resolving {
        Box::pin(async move {
            let found: Vec<SocketAddr> = tokio::net::lookup_host((name.as_str(), 443)).await?.filter(|a| is_public(a.ip())).collect();
            if found.is_empty() {
                return Err("not a public address".into());
            }
            Ok(Box::new(found.into_iter()) as Addrs)
        })
    }
}

/// A name that is a website's: letters, digits, dots and dashes, with a dot, and not an address or a local name.
fn is_site(host: &str) -> bool {
    host.len() <= 253
        && host.contains('.')
        && host.parse::<IpAddr>().is_err()
        && host.split('.').all(|l| !l.is_empty() && l.len() <= 63 && !l.starts_with('-') && !l.ends_with('-') && l.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-'))
        && !["local", "internal", "lan", "localhost", "home", "corp", "onion", "i2p"].iter().any(|t| host.ends_with(&format!(".{t}")))
}

fn client() -> Result<Client, Failure> {
    Client::builder()
        .dns_resolver(Arc::new(PublicOnly))
        .redirect(Policy::custom(|attempt| {
            let ok = attempt.previous().len() < 3 && attempt.url().scheme() == "https" && attempt.url().host_str().is_some_and(is_site);
            if ok { attempt.follow() } else { attempt.stop() }
        }))
        .timeout(Duration::from_secs(8))
        .user_agent("inkan")
        .build()
        .map_err(|_| failed("cannot start the network"))
}

async fn get(client: &Client, url: Url, limit: usize) -> Result<(Vec<u8>, Option<String>), Failure> {
    if url.scheme() != "https" || !url.host_str().is_some_and(is_site) {
        return Err(failed("not a website"));
    }
    let mut response = client.get(url).send().await.map_err(|_| failed("cannot reach the site"))?;
    if !response.status().is_success() {
        return Err(failed("the site has no such page"));
    }
    let kind = response.headers().get("content-type").and_then(|v| v.to_str().ok()).map(str::to_lowercase);
    let mut body = Vec::new();
    while let Some(chunk) = response.chunk().await.map_err(|_| failed("the site stopped answering"))? {
        if body.len() + chunk.len() > limit {
            return Err(failed("too big"));
        }
        body.extend_from_slice(&chunk);
    }
    Ok((body, kind))
}

/// The icon addresses that a page names, the best first: bigger touch icons, then plain ones.
fn named_icons(page: &str, base: &Url) -> Vec<Url> {
    // ASCII only, so that a place in one is the same place in the other.
    let lower = page.to_ascii_lowercase();
    let mut found: Vec<(u32, Url)> = Vec::new();
    let mut from = 0;
    while let Some(at) = lower[from..].find("<link") {
        let start = from + at;
        let Some(end) = lower[start..].find('>') else { break };
        let tag = &page[start..start + end];
        from = start + end;
        let attr = |name: &str| -> Option<String> {
            let low = tag.to_ascii_lowercase();
            let key = format!("{name}=");
            let i = low.find(&key)? + key.len();
            let rest = &tag[i..];
            let quote = rest.chars().next().filter(|c| *c == '"' || *c == '\'');
            let (value, _) = match quote {
                Some(q) => rest[1..].split_once(q)?,
                None => rest.split_once([' ', '/']).unwrap_or((rest, "")),
            };
            Some(value.to_string())
        };
        let (Some(rel), Some(href)) = (attr("rel"), attr("href")) else { continue };
        let rel = rel.to_lowercase();
        if !rel.contains("icon") || rel.contains("mask") {
            continue;
        }
        let size = attr("sizes").and_then(|s| s.split('x').next().and_then(|n| n.parse::<u32>().ok())).unwrap_or(0);
        // Close to what is shown, and not larger than it needs to be.
        let rank = if (SIDE..=256).contains(&size) { 3 } else if size > 0 { 2 } else { 1 };
        if let Ok(url) = base.join(href.trim()) {
            found.push((rank, url));
        }
    }
    found.sort_by_key(|(rank, _)| std::cmp::Reverse(*rank));
    found.into_iter().map(|(_, url)| url).collect()
}

fn shrunk(bytes: &[u8]) -> Result<Vec<u8>, Failure> {
    let decoded = ImageReader::new(Cursor::new(bytes)).with_guessed_format().map_err(|_| failed("not a picture"))?;
    // A picture that is huge once decoded can fill the memory.
    let (w, h) = decoded.into_dimensions().map_err(|_| failed("not a picture"))?;
    if w == 0 || h == 0 || w > 4096 || h > 4096 {
        return Err(failed("not a picture"));
    }
    let img = ImageReader::new(Cursor::new(bytes)).with_guessed_format().ok().and_then(|r| r.decode().ok()).ok_or_else(|| failed("not a picture"))?;
    let img = img.resize(SIDE, SIDE, FilterType::Lanczos3);
    let mut out = Vec::new();
    img.write_to(&mut Cursor::new(&mut out), ImageFormat::Png).map_err(|_| failed("cannot make the picture"))?;
    Ok(out)
}

async fn find(host: String) -> Reply {
    if !is_site(&host) {
        return Err(failed("not a website"));
    }
    let client = client()?;
    let home = Url::parse(&format!("https://{host}/")).map_err(|_| failed("not a website"))?;
    let mut tries: Vec<Url> = Vec::new();
    if let Ok((page, kind)) = get(&client, home.clone(), PAGE_LIMIT).await
        && kind.as_deref().is_none_or(|k| k.contains("html"))
    {
        tries = named_icons(&String::from_utf8_lossy(&page), &home);
    }
    tries.push(home.join("favicon.ico").map_err(|_| failed("not a website"))?);
    tries.truncate(4);
    for url in tries {
        if let Ok((bytes, _)) = get(&client, url, ICON_LIMIT).await
            && let Ok(png) = shrunk(&bytes)
        {
            return Ok(png);
        }
    }
    Err(failed("the site has no icon"))
}

/// Job: the icon of a site as a PNG of up to 64 pixels, or an error.
///
/// # Safety
/// `host` must address `len` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_icon(host: *const u8, len: usize) -> u64 {
    let host = unsafe { slice(host, len) };
    reply(|| {
        let host = utf8(host)?.to_lowercase();
        job::start(async {
            match tokio::time::timeout(Duration::from_secs(15), find(host)).await {
                Ok(found) => found,
                Err(_) => Err(failed("the site is too slow")),
            }
        })
    })
}

/// The pixels of a small picture in the middle of a square of 64: RGBA, straight alpha, row by row.
///
/// # Safety
/// `png` must address `len` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_icon_pixels(png: *const u8, len: usize) -> u64 {
    let png = unsafe { slice(png, len) };
    reply(|| {
        let picture = image::load_from_memory_with_format(png, ImageFormat::Png).map_err(|_| failed("not a picture"))?;
        let picture = if picture.width() > SIDE || picture.height() > SIDE { picture.thumbnail(SIDE, SIDE) } else { picture }.into_rgba8();
        let mut square = image::RgbaImage::new(SIDE, SIDE);
        image::imageops::overlay(&mut square, &picture, ((SIDE - picture.width()) / 2).into(), ((SIDE - picture.height()) / 2).into());
        Ok(square.into_raw())
    })
}
