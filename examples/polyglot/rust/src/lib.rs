//! The Rust extension of the polyglot project: the command
//! `::rust::stats TEXT`, which reads Markdown and counts its words,
//! headings, links, and code blocks, and hashes the text with FNV-1a 64.
//! The count goes one line at a time: a line that starts with `#` is a
//! heading, a line in a fence of three backquotes is code, and `](`
//! starts a link. After the count it calls the Tcl procedure `app::stats`
//! with the numbers, so the window shows them: Rust calls back into Tcl.
//!
//! The build of the project compiles the crate to WebAssembly, and the
//! macro `ztcl::commands!` registers the function at the start
//! (ztcl#2379). The embed form (../embed/rust) has the same count.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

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
pub fn count(md: &str) -> Stats {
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

/// `::rust::stats TEXT`: the counts, given to `app::stats` and as the result.
fn stats(args: &[&str]) -> Result<String, String> {
    let text = args.first().copied().unwrap_or("");
    let s = count(text);
    let line = format!("{} {} {} {} {:016x}", s.words, s.headings, s.links, s.code, s.hash);
    // The call back into Tcl: the words are numbers, so they need no quotes.
    ztcl::eval(&format!("app::stats {line}"))?;
    Ok(line)
}

ztcl::commands!(stats);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn counts_markdown() {
        let s = count("# Title\n\nSome [link](x) and more.\n\n```\ncode 1\ncode 2\n```\n## End\n");
        assert_eq!((s.words, s.headings, s.links, s.code), (6, 2, 1, 2));
    }

    #[test]
    fn hashes_with_fnv1a() {
        assert_eq!(fnv1a(b""), 0xcbf2_9ce4_8422_2325);
        assert_eq!(fnv1a(b"a"), 0xaf63_dc4c_8601_ec8c);
    }
}
