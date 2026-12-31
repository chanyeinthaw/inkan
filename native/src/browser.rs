//! Randomness in a browser, from `crypto.getRandomValues`. Built with `--cfg getrandom_backend="custom"`.

unsafe extern "C" {
    fn inkan_browser_random(out: *mut u8, len: usize);
}

/// The name and signature that `getrandom` looks for.
#[unsafe(no_mangle)]
unsafe extern "Rust" fn __getrandom_v03_custom(out: *mut u8, len: usize) -> Result<(), getrandom::Error> {
    unsafe { inkan_browser_random(out, len) };
    Ok(())
}
