//! How hard a password is to guess.

use crate::{reply, slice, utf8};

/// 0 to 4, by zxcvbn. `about` has words that whoever guesses knows too, one per line, such as the name and website.
///
/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_strength(text: *const u8, text_len: usize, about: *const u8, about_len: usize) -> u64 {
    let (text, about) = unsafe { (slice(text, text_len), slice(about, about_len)) };
    reply(|| {
        let words: Vec<&str> = utf8(about)?.lines().collect();
        Ok(vec![zxcvbn::zxcvbn(utf8(text)?, &words).score() as u8])
    })
}
