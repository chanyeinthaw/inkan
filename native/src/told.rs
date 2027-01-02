//! What one call of a library tells another one that waits for it, each on a thread of its own. Only the last counts.

use crate::{reply, slice};
use std::sync::{Condvar, LazyLock, Mutex};
use std::time::Duration;

/// How often something was told, and what was last.
type Last = (u64, Vec<u8>);

static TOLD: LazyLock<(Mutex<Last>, Condvar)> = LazyLock::new(Default::default);

/// # Safety
/// `text` must be readable for `len`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_told_put(text: *const u8, len: usize) {
    let text = unsafe { slice(text, len) }.to_vec();
    let mut last = TOLD.0.lock().unwrap_or_else(|e| e.into_inner());
    *last = (last.0 + 1, text);
    TOLD.1.notify_all();
}

/// Blocks until the count is another than `count`, for `ms` at most. Answers `[count: u64][text]`, little endian.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_told_next(count: u64, ms: u64) -> u64 {
    let last = TOLD.0.lock().unwrap_or_else(|e| e.into_inner());
    let waited = TOLD.1.wait_timeout_while(last, Duration::from_millis(ms), |last| last.0 == count);
    let (last, _) = waited.unwrap_or_else(|e| e.into_inner());
    let found = [&last.0.to_le_bytes()[..], &last.1].concat();
    drop(last);
    reply(|| Ok(found))
}
