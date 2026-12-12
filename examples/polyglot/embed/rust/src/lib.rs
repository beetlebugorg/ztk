//! The Rust part of the polyglot example: the command `rust::stats`,
//! which reads Markdown and counts its words, headings, links, and code
//! blocks, and hashes the text with FNV-1a 64. The count goes one line
//! at a time: a line that starts with `#` is a heading, a line in a fence
//! of three backquotes is code, and `](` starts a link. After the count
//! it calls the Tcl procedure `app::stats` with the numbers, so the
//! window shows them: Rust calls back into Tcl.
//!
//! The Go program calls `polyglot_rust_register` with the `Tcl_Interp *`
//! of its app, so Go, Rust, and the Tcl script share one interpreter.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

use std::ffi::c_void;
use ztk::Ztk;

/// The counts of a Markdown text.
#[derive(Debug, Default, PartialEq)]
pub struct Stats {
    pub words: usize,
    pub headings: usize,
    pub links: usize,
    pub code: usize,
    pub hash: u64,
}

/// Counts the words, headings, links, and lines of code of `md`.
pub fn stats(md: &str) -> Stats {
    let mut s = Stats {
        hash: fnv1a(md.as_bytes()),
        ..Stats::default()
    };
    let mut fence = false;
    for line in md.lines() {
        let t = line.trim_start();
        if t.starts_with("```") {
            fence = !fence;
            continue;
        }
        if fence {
            s.code += 1;
            continue;
        }
        if t.starts_with('#') {
            s.headings += 1;
        }
        s.links += t.matches("](").count();
        s.words += t
            .split_whitespace()
            .filter(|w| w.chars().any(|c| c.is_alphanumeric()))
            .count();
    }
    s
}

/// FNV-1a with 64 bits.
pub fn fnv1a(b: &[u8]) -> u64 {
    b.iter().fold(0xcbf2_9ce4_8422_2325u64, |h, &x| {
        (h ^ x as u64).wrapping_mul(0x0100_0000_01b3)
    })
}

/// Adds `rust::stats TEXT` to the interpreter `interp`. The Go program
/// calls it once, before the script runs.
///
/// # Safety
///
/// `interp` is the `Tcl_Interp *` of a live app of libztk.
#[no_mangle]
pub unsafe extern "C" fn polyglot_rust_register(interp: *mut c_void) {
    let app = Ztk::from_interp(interp);
    app.command("rust::stats", move |args| {
        let text = args.first().map(String::as_str).unwrap_or("");
        let s = stats(text);
        let hash = format!("{:016x}", s.hash);
        let n = |v: usize| v.to_string();
        // The call back into Tcl: the window shows the numbers.
        let app = unsafe { Ztk::from_interp(interp) };
        app.eval(&[
            "app::stats",
            &n(s.words),
            &n(s.headings),
            &n(s.links),
            &n(s.code),
            &hash,
        ])
        .map_err(|e| e.to_string())?;
        Ok(format!(
            "{} {} {} {} {}",
            s.words, s.headings, s.links, s.code, hash
        ))
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn counts_markdown() {
        let s = stats("# Title\n\nSome [link](x) and more.\n\n```\ncode 1\ncode 2\n```\n## End\n");
        assert_eq!((s.words, s.headings, s.links, s.code), (6, 2, 1, 2));
    }

    #[test]
    fn hashes_with_fnv1a() {
        assert_eq!(fnv1a(b""), 0xcbf2_9ce4_8422_2325);
        assert_eq!(fnv1a(b"a"), 0xaf63_dc4c_8601_ec8c);
    }
}
