// The entry example of docs/widgets/entry.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn cell(row: i32, column: i32, sticky: &str, pady: i32) -> Grid {
    Grid { row: Some(row), column: Some(column), sticky: Some(sticky.into()), padx: Some(8), pady: Some(pady), ..Default::default() }
}

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Sign in")?;
    ztk.style_add("Label.muted { color: var(--muted); }")?;
    let email = ztk.variable(String::from("ada@example.com"))?;
    let status = ztk.variable(String::new())?;
    Toplevel { w: root.clone() }.set(ToplevelOptions { padx: Some(16), pady: Some(16), ..Default::default() })?;
    let le = ztk.label(&root, LabelOptions { text: Some("Email".into()), ..Default::default() })?;
    let e = ztk.entry(&root, EntryOptions { textvariable: Some(email.clone()), width: Some(24), ..Default::default() })?;
    let lp = ztk.label(&root, LabelOptions { text: Some("Password".into()), ..Default::default() })?;
    let pw = ztk.entry(&root, EntryOptions { show: Some("•".into()), width: Some(24),
        placeholder: Some("8 characters or more".into()), ..Default::default() })?;
    let s2 = status.clone();
    let go = ztk.button(&root, ButtonOptions { text: Some("Sign in".into()), command: Some(Box::new(move |_| {
        let _ = s2.set(format!("Signed in as {}", email.get().unwrap_or_default()));
    })), ..Default::default() })?;
    go.w.class_add("primary")?;
    let s = ztk.label(&root, LabelOptions { textvariable: Some(status), ..Default::default() })?;
    s.w.class_add("muted")?;
    le.w.grid(cell(0, 0, "e", 4))?;
    e.w.grid(cell(0, 1, "w", 4))?;
    lp.w.grid(cell(1, 0, "e", 4))?;
    pw.w.grid(cell(1, 1, "w", 4))?;
    go.w.grid(cell(2, 1, "w", 8))?;
    s.w.grid(cell(3, 1, "w", 0))?;
    ztk.run();
    Ok(())
}
