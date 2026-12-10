//! A run loop of the system that a feature needs on the main thread,
//! for a backend that does not run it (ztk#1809).
//!
//! The WKWebView of `ztk::webview` on macOS does all of its work in the
//! main run loop of CoreFoundation: the load, the messages of the page,
//! and the snapshots. The AppKit backend runs that loop in its wait. The
//! headless backend sleeps on a pipe instead, so the engine sets `loop`
//! at its open, and the wait of the headless backend runs it in place
//! of the sleep, and its wake ends it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

pub const Loop = struct {
    /// Runs the loop for at most `timeout_us`. False when the loop has
    /// no source, so it returned at once and the caller sleeps as usual.
    run: *const fn (timeout_us: i64) bool,
    /// Ends a `run` from any thread.
    wake: *const fn () void,
};

pub var loop: ?Loop = null;
