//! QR codes of links, to show in a terminal or window.

use crate::{ERR_INTERNAL, Failure, reply, slice};
use qrcode::{Color, EcLevel, QrCode};

/// Answers the rows as lines of `1` for dark and `0` for light, without a border.
///
/// # Safety
/// `text` must address `len` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn inkan_qr(text: *const u8, len: usize) -> u64 {
    let text = unsafe { slice(text, len) };
    reply(|| {
        let code = QrCode::with_error_correction_level(text, EcLevel::L)
            .map_err(|_| Failure::new(ERR_INTERNAL, "the link is too long for a QR code"))?;
        let mut out = Vec::new();
        for row in code.to_colors().chunks(code.width()) {
            out.extend(row.iter().map(|c| if *c == Color::Dark { b'1' } else { b'0' }));
            out.push(b'\n');
        }
        Ok(out)
    })
}
