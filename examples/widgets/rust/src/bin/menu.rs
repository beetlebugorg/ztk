// The menu example of docs/widgets/menus.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Sketch")?;
    ztk.style_add("Label.muted { color: var(--muted); }")?;
    let status = ztk.variable(String::from("Click File, press F10, or right-click"))?;
    let grid = ztk.variable(true)?;
    let size = ztk.variable(String::from("Small"))?;
    let say = |text: &'static str| -> Option<Command> {
        let s = status.clone();
        Some(Box::new(move |_| {
            let _ = s.set(text.to_string());
        }))
    };
    let plain = || MenuOptions { tearoff: Some(false), ..Default::default() };
    let bar = ztk.menu(&root, plain())?;
    bar.attach(&root)?;
    let file = ztk.menu(&bar.w, plain())?;
    let edit = ztk.menu(&bar.w, plain())?;
    let view = ztk.menu(&bar.w, plain())?;
    for (label, m) in [("File", &file), ("Edit", &edit), ("View", &view)] {
        bar.w.menu_add("cascade", MenuEntry { label: Some(label.into()), menu: Some(m.w.path.clone()), underline: Some(0), ..Default::default() })?;
    }
    let entry = |label: &str, acc: &str, command: Option<Command>| MenuEntry {
        label: Some(label.into()), accelerator: Some(acc.into()), command, ..Default::default()
    };
    file.w.menu_add("command", entry("New", "Ctrl+N", say("New sketch")))?;
    file.w.menu_add("command", entry("Open...", "Ctrl+O", say("Open a sketch")))?;
    file.add_separator()?;
    file.w.menu_add("command", entry("Close", "Ctrl+W", say("Closed")))?;
    edit.w.menu_add("command", entry("Undo", "Ctrl+Z", say("Undid the last stroke")))?;
    edit.w.menu_add("command", MenuEntry { label: Some("Redo".into()), state: Some("disabled".into()), ..Default::default() })?;
    let (s, g) = (status.clone(), grid.clone());
    view.w.menu_add("checkbutton", MenuEntry { label: Some("Show grid".into()), variable: Some(grid.name.clone()),
        command: Some(Box::new(move |_| {
            let _ = s.set(format!("Grid: {}", if g.get().unwrap_or(false) { 1 } else { 0 }));
        })), ..Default::default() })?;
    for v in ["Small", "Large"] {
        let (s, z) = (status.clone(), size.clone());
        view.w.menu_add("radiobutton", MenuEntry { label: Some(v.into()), variable: Some(size.name.clone()), value: Some(v.into()),
            command: Some(Box::new(move |_| {
                let _ = s.set(format!("Size: {}", z.get().unwrap_or_default()));
            })), ..Default::default() })?;
    }
    let mb = ztk.menubutton(&root, MenubuttonOptions { text: Some("Brush size".into()), menu: Some(view.w.path.clone()),
        direction: Some("below".into()), ..Default::default() })?;
    let label = ztk.label(&root, LabelOptions { textvariable: Some(status.clone()), anchor: Some(Anchor::W), ..Default::default() })?;
    label.w.class_add("muted")?;
    label.w.pack(Pack { side: Some(Side::Bottom), fill: Some(Fill::X), padx: Some(16), pady: Some(8), ..Default::default() })?;
    mb.w.pack(Pack { anchor: Some(Anchor::Nw), padx: Some(16), pady: Some(16), ..Default::default() })?;
    // A right click shows the Edit menu at the pointer.
    let ew = edit.w.clone();
    root.bind("<Button-3>", Box::new(move |_, e| {
        let _ = ew.popup(e.x_root, e.y_root);
    }))?;
    ztk.run();
    Ok(())
}
