//! The calls of a notebook: its pages and their tabs.
//! SPDX-License-Identifier: BSD-2-Clause
use crate::{EditState, Error, Notebook, Result, Widget};

/// The options of the tab of a page. A `None` field keeps its value.
#[derive(Default, Clone, Debug)]
pub struct Tab {
    pub text: Option<String>,
    pub state: Option<EditState>,
}

impl Tab {
    fn words(&self) -> Vec<String> {
        let mut w = Vec::new();
        if let Some(t) = &self.text {
            w.push("-text".into());
            w.push(t.clone());
        }
        if let Some(s) = self.state {
            w.push("-state".into());
            w.push(s.word().into());
        }
        w
    }
}

fn int(s: String) -> Result<usize> {
    s.parse().map_err(|_| Error::Refused(format!("expected integer but got \"{s}\"")))
}

impl Notebook {
    fn with_tab(&self, op: &str, page: &Widget, tab: &Tab) -> Result<()> {
        let words = tab.words();
        let mut all = vec![self.w.path.as_str(), op, page.path.as_str()];
        all.extend(words.iter().map(String::as_str));
        self.w.eval(&all).map(|_| ())
    }

    /// Adds `page`, a widget whose parent is the notebook, as the last
    /// page, with the tab `tab`.
    pub fn add(&self, page: &Widget, tab: Tab) -> Result<()> {
        self.with_tab("add", page, &tab)
    }

    /// Shows `page`, as a click on its tab does.
    pub fn select(&self, page: &Widget) -> Result<()> {
        self.w.eval(&[&self.w.path, "select", &page.path]).map(|_| ())
    }

    /// The number of the page that shows, from 0, or `None` with no page.
    pub fn selected(&self) -> Result<Option<usize>> {
        if self.count()? == 0 {
            return Ok(None);
        }
        int(self.w.eval(&[&self.w.path, "index", "current"])?).map(Some)
    }

    /// The count of pages.
    pub fn count(&self) -> Result<usize> {
        int(self.w.eval(&[&self.w.path, "index", "end"])?)
    }

    /// Changes the tab of `page`.
    pub fn set_tab(&self, page: &Widget, tab: Tab) -> Result<()> {
        self.with_tab("tab", page, &tab)
    }

    /// Takes `page` out of the notebook. The widget stays, hidden.
    pub fn forget(&self, page: &Widget) -> Result<()> {
        self.w.eval(&[&self.w.path, "forget", &page.path]).map(|_| ())
    }
}
