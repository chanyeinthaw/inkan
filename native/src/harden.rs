//! Keeps what this program has in memory out of files and away from other programs, and lets it tidy up when it is ended.

use std::sync::atomic::{AtomicI32, Ordering::SeqCst};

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

/// The program that this one runs, and a signal that came before it was there.
static CHILD: AtomicI32 = AtomicI32::new(0);
static EARLY: AtomicI32 = AtomicI32::new(0);

extern "C" fn pass_on(signal: libc::c_int) {
    match CHILD.load(SeqCst) {
        0 => EARLY.store(signal, SeqCst),
        child => unsafe {
            libc::kill(child, signal);
        },
    }
}

/// From now on, signals that end a program go to the one that this one runs, so that this one goes on and tidies up.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_hold_end() {
    for signal in [libc::SIGINT, libc::SIGTERM, libc::SIGHUP] {
        unsafe {
            let mut action: libc::sigaction = std::mem::zeroed();
            // `nohup` has it ignored, which stays so.
            if libc::sigaction(signal, std::ptr::null(), &mut action) != 0 || action.sa_sigaction == libc::SIG_IGN {
                continue;
            }
            action = std::mem::zeroed();
            action.sa_sigaction = pass_on as extern "C" fn(libc::c_int) as usize;
            action.sa_flags = libc::SA_RESTART;
            libc::sigaction(signal, &action, std::ptr::null_mut());
        }
    }
}

/// Which program gets them, or 0 once it ended.
#[unsafe(no_mangle)]
pub extern "C" fn inkan_pass_end_to(child: u32) {
    CHILD.store(child as i32, SeqCst);
    if child != 0 {
        let early = EARLY.swap(0, SeqCst);
        if early != 0 {
            pass_on(early);
        }
    }
}
