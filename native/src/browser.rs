//! What the library needs in a browser. Built with `--cfg getrandom_backend="custom"`.

use std::alloc::{GlobalAlloc, Layout};

unsafe extern "C" {
    /// From JavaScript, by `crypto.getRandomValues`.
    fn inkan_browser_random(out: *mut u8, len: usize);
    fn blood_alloc(size: usize, align: usize) -> *mut u8;
    fn blood_free(at: *mut u8, size: usize);
}

/// Blood's allocator. A module has one memory, and two allocators would hand out the same parts of it.
struct Shared;

unsafe impl GlobalAlloc for Shared {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        unsafe { blood_alloc(layout.size(), layout.align()) }
    }
    unsafe fn dealloc(&self, at: *mut u8, layout: Layout) {
        unsafe { blood_free(at, layout.size()) }
    }
}

#[global_allocator]
static SHARED: Shared = Shared;

/// The name and signature that `getrandom` looks for.
#[unsafe(no_mangle)]
unsafe extern "Rust" fn __getrandom_v03_custom(out: *mut u8, len: usize) -> Result<(), getrandom::Error> {
    unsafe { inkan_browser_random(out, len) };
    Ok(())
}
