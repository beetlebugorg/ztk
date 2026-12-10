//! The calls of a text. A place in the text is an index of Tk: "1.0" is
//! the first character, "end" the end, "end-1c" the last character, and
//! "insert" the cursor.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
use crate::{Result, Text};

impl Text {
    /// Inserts `s` at the index `at`.
    pub fn insert(&self, at: &str, s: &str) -> Result<()> {
        self.w.eval(&[&self.w.path, "insert", at, s]).map(|_| ())
    }

    /// Deletes the characters from `from` to before `to`.
    pub fn delete(&self, from: &str, to: &str) -> Result<()> {
        self.w.eval(&[&self.w.path, "delete", from, to]).map(|_| ())
    }

    /// The characters from `from` to before `to`.
    pub fn range(&self, from: &str, to: &str) -> Result<String> {
        self.w.eval(&[&self.w.path, "get", from, to])
    }

    /// The whole text, with no newline at the end.
    pub fn content(&self) -> Result<String> {
        self.range("1.0", "end-1c")
    }

    /// Replaces the whole text with `s`.
    pub fn set_content(&self, s: &str) -> Result<()> {
        self.delete("1.0", "end")?;
        self.insert("end", s)
    }

    /// Scrolls the text so that the index `at` shows.
    pub fn see(&self, at: &str) -> Result<()> {
        self.w.eval(&[&self.w.path, "see", at]).map(|_| ())
    }
}
