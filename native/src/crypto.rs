//! Crypto for the vault. Changing anything here makes existing vaults unreadable.

use crate::{ERR_CRYPTO, Failure, reply, slice};
use chacha20poly1305::aead::{Aead, Payload};
use chacha20poly1305::{KeyInit, XChaCha20Poly1305, XNonce};

fn failed(message: &str) -> Failure {
    Failure::new(ERR_CRYPTO, message)
}

fn cipher(key: &[u8]) -> Result<XChaCha20Poly1305, Failure> {
    XChaCha20Poly1305::new_from_slice(key).map_err(|_| failed("invalid key length"))
}

fn nonce(bytes: &[u8]) -> Result<&XNonce, Failure> {
    if bytes.len() != 24 {
        return Err(failed("invalid nonce length"));
    }
    Ok(XNonce::from_slice(bytes))
}

/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_xchacha_seal(
    key: *const u8, key_len: usize, iv: *const u8, iv_len: usize, data: *const u8, data_len: usize, aad: *const u8,
    aad_len: usize,
) -> u64 {
    let (key, iv, msg, aad) =
        unsafe { (slice(key, key_len), slice(iv, iv_len), slice(data, data_len), slice(aad, aad_len)) };
    reply(|| cipher(key)?.encrypt(nonce(iv)?, Payload { msg, aad }).map_err(|_| failed("encryption failed")))
}

/// # Safety
/// Each pointer must address its given length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_xchacha_open(
    key: *const u8, key_len: usize, iv: *const u8, iv_len: usize, data: *const u8, data_len: usize, aad: *const u8,
    aad_len: usize,
) -> u64 {
    let (key, iv, msg, aad) =
        unsafe { (slice(key, key_len), slice(iv, iv_len), slice(data, data_len), slice(aad, aad_len)) };
    reply(|| cipher(key)?.decrypt(nonce(iv)?, Payload { msg, aad }).map_err(|_| failed("decryption failed")))
}
