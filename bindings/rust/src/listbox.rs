//! The calls of a listbox: its lines and its selection.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
use crate::{Error, Listbox, Result};

/// The place of a line of a listbox: its number from 0, or the end.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Index {
    At(usize),
    End,
}

impl Index {
    fn word(self) -> String {
        match self {
            Index::At(n) => n.to_string(),
            Index::End => "end".into(),
        }
    }
}

impl Listbox {
    /// Inserts `lines` before `at`.
    pub fn insert(&self, at: Index, lines: &[&str]) -> Result<()> {
        let at = at.word();
        let mut words = vec![self.w.path.as_str(), "insert", at.as_str()];
        words.extend_from_slice(lines);
        self.w.eval(&words).map(|_| ())
    }

    /// Deletes the lines from `first` to `last`, both included.
    pub fn delete(&self, first: Index, last: Index) -> Result<()> {
        self.w.eval(&[&self.w.path, "delete", &first.word(), &last.word()]).map(|_| ())
    }

    /// The count of lines.
    pub fn size(&self) -> Result<usize> {
        let s = self.w.eval(&[&self.w.path, "size"])?;
        s.parse().map_err(|_| Error::Refused(format!("expected integer but got \"{s}\"")))
    }

    /// The text of one line.
    pub fn item(&self, at: Index) -> Result<String> {
        self.w.eval(&[&self.w.path, "get", &at.word()])
    }

    /// The numbers of the selected lines, in order.
    pub fn selection(&self) -> Result<Vec<usize>> {
        let s = self.w.eval(&[&self.w.path, "curselection"])?;
        s.split_whitespace()
            .map(|n| n.parse().map_err(|_| Error::Refused(format!("expected integer but got \"{n}\""))))
            .collect()
    }

    /// Selects the lines from `first` to `last` too.
    pub fn select(&self, first: Index, last: Index) -> Result<()> {
        self.w.eval(&[&self.w.path, "selection", "set", &first.word(), &last.word()]).map(|_| ())
    }

    /// Clears the selection.
    pub fn clear_selection(&self) -> Result<()> {
        self.w.eval(&[&self.w.path, "selection", "clear", "0", "end"]).map(|_| ())
    }

    /// Scrolls the list so that line `at` shows.
    pub fn see(&self, at: Index) -> Result<()> {
        self.w.eval(&[&self.w.path, "see", &at.word()]).map(|_| ())
    }
}
