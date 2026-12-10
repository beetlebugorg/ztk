//! The calls of a menu: its entries, and the menu bar of a window.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
use crate::{Error, Menu, Result, Var, Widget};

impl Menu {
    /// Adds an entry that calls `f` when the user picks it.
    pub fn add_command(&self, label: &str, f: impl FnMut(&Widget) + 'static) -> Result<()> {
        let name = self.w.command(Box::new(f));
        self.w.eval(&[&self.w.path, "add", "command", "-label", label, "-command", &name]).map(|_| ())
    }

    /// Adds an entry with a check mark: on while `v` is true.
    pub fn add_checkbutton(&self, label: &str, v: &Var<bool>) -> Result<()> {
        self.w.eval(&[&self.w.path, "add", "checkbutton", "-label", label, "-variable", &v.name]).map(|_| ())
    }

    /// Adds one choice of a group: a pick puts `value` in `v`.
    pub fn add_radiobutton(&self, label: &str, value: &str, v: &Var<String>) -> Result<()> {
        self.w
            .eval(&[&self.w.path, "add", "radiobutton", "-label", label, "-value", value, "-variable", &v.name])
            .map(|_| ())
    }

    /// Adds a line between entries.
    pub fn add_separator(&self) -> Result<()> {
        self.w.eval(&[&self.w.path, "add", "separator"]).map(|_| ())
    }

    /// Adds an entry that opens `sub`, a menu whose parent is this menu.
    pub fn add_cascade(&self, label: &str, sub: &Menu) -> Result<()> {
        self.w.eval(&[&self.w.path, "add", "cascade", "-label", label, "-menu", &sub.w.path]).map(|_| ())
    }

    /// Picks the entry `at`, from 0, as the user would.
    pub fn invoke(&self, at: usize) -> Result<()> {
        self.w.eval(&[&self.w.path, "invoke", &at.to_string()]).map(|_| ())
    }

    /// The count of entries, with the tear-off line when there is one.
    pub fn count(&self) -> Result<usize> {
        let s = self.w.eval(&[&self.w.path, "index", "end"])?;
        if s == "none" {
            return Ok(0);
        }
        s.parse::<usize>()
            .map(|n| n + 1)
            .map_err(|_| Error::Refused(format!("expected integer but got \"{s}\"")))
    }

    /// Makes the menu the menu bar of `window`, such as `ui.root()`.
    pub fn attach(&self, window: &Widget) -> Result<()> {
        self.w.eval(&[&window.path, "configure", "-menu", &self.w.path]).map(|_| ())
    }
}
