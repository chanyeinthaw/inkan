//! Keeps what this program has in memory out of files and away from other programs.

/// No core dumps, for this program and those it starts. On Linux other programs of the same user cannot read its
/// memory either, which a program that it starts does not inherit.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_harden() {
    let none = libc::rlimit { rlim_cur: 0, rlim_max: 0 };
    unsafe { libc::setrlimit(libc::RLIMIT_CORE, &none) };
    #[cfg(target_os = "linux")]
    unsafe {
        libc::prctl(libc::PR_SET_DUMPABLE, 0, 0, 0, 0)
    };
}
