//! Unpacking zip files, such as what other password managers export.

use crate::{ERR_INTERNAL, Failure, reply, slice};
use std::io::{Cursor, Read};
use zip::ZipArchive;

/// More than this in all is no export but a trap.
const MAX_BYTES: u64 = 1 << 30;

/// All files as `[name length: u32][name][length: u32][content]`, one after the other.
///
/// # Safety
/// `data` must be readable for `len` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_unzip(data: *const u8, len: usize) -> u64 {
    let data = unsafe { slice(data, len) };
    reply(|| {
        let bad = |e: String| Failure::new(ERR_INTERNAL, e);
        let mut archive = ZipArchive::new(Cursor::new(data)).map_err(|e| bad(e.to_string()))?;
        let mut out = Vec::new();
        for i in 0..archive.len() {
            let file = archive.by_index(i).map_err(|e| bad(e.to_string()))?;
            if file.is_dir() {
                continue;
            }
            let name = file.name().as_bytes().to_vec();
            let mut content = Vec::new();
            let left = MAX_BYTES.saturating_sub(out.len() as u64);
            file.take(left + 1).read_to_end(&mut content).map_err(|e| bad(e.to_string()))?;
            if content.len() as u64 > left {
                return Err(bad("the file is too large".into()));
            }
            out.extend_from_slice(&(name.len() as u32).to_le_bytes());
            out.extend_from_slice(&name);
            out.extend_from_slice(&(content.len() as u32).to_le_bytes());
            out.extend_from_slice(&content);
        }
        Ok(out)
    })
}
