// The notebook example of docs/widgets/panes.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Preferences")?;
    let n = ztk.notebook(&root, NotebookOptions::default())?;
    let mut pages = Vec::new();
    for title in ["General", "Network", "Advanced"] {
        let p = ztk.frame(&n.w, FrameOptions { padx: Some(16), pady: Some(12), ..Default::default() })?;
        n.add(&p.w, &NotebookTabOptions { text: Some(title.into()), underline: Some(0), ..Default::default() })?;
        pages.push(p);
    }
    for (i, text) in ["Open at login", "Show in the menu bar", "Play sounds"].into_iter().enumerate() {
        let c = ztk.checkbutton(&pages[0].w, CheckbuttonOptions { text: Some(text.into()),
            variable: Some(ztk.variable(i == 0)?), ..Default::default() })?;
        c.w.class_add("switch")?;
        c.w.pack(Pack { anchor: Some(Anchor::W), pady: Some(4), ..Default::default() })?;
    }
    let proxy = ztk.variable(String::from("none"))?;
    for (v, t) in [("none", "No proxy"), ("system", "Use the system proxy")] {
        let r = ztk.radiobutton(&pages[1].w, RadiobuttonOptions { text: Some(t.into()), variable: Some(proxy.clone()),
            value: Some(v.into()), ..Default::default() })?;
        r.w.pack(Pack { anchor: Some(Anchor::W), pady: Some(4), ..Default::default() })?;
    }
    n.set_tab(&pages[2].w, &NotebookTabOptions { state: Some(NotebookTabState::Disabled), ..Default::default() })?;
    n.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), padx: Some(8), pady: Some(8), ..Default::default() })?;
    ztk.run();
    Ok(())
}
