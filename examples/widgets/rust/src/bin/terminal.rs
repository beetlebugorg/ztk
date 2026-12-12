// The terminal example of docs/widgets/terminal.md in Rust: the shell of
// ztcl in a terminal widget.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("ztcl shell")?;
    let t = ztk.terminal(&root, TerminalOptions { shell: Some(true), width: Some(60), height: Some(14), ..Default::default() })?;
    t.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() })?;
    t.w.focus()?;
    ztk.run();
    Ok(())
}
