// The treeview example of docs/widgets/tree.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use std::collections::HashMap;
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Files")?;
    ztk.style_add("Label.muted { color: var(--muted); }")?;
    let tree = ztk.treeview(&root, TreeviewOptions { columns: Some("size modified".into()), height: Some(6), ..Default::default() })?;
    let t = tree.w.clone();
    for (column, text) in [("#0", "Name"), ("size", "Size"), ("modified", "Modified")] {
        t.treeview_set_heading(column, "-text", text)?;
        t.treeview_set_heading(column, "-anchor", "w")?;
    }
    t.treeview_set_column("#0", "-width", "150")?;
    t.treeview_set_column("size", "-width", "70")?;
    t.treeview_set_column("size", "-anchor", "e")?;
    t.treeview_set_column("modified", "-width", "90")?;
    // The name and the size of the file of each id of the treeview.
    let mut files: HashMap<String, String> = HashMap::new();
    let mut add = |parent: &str, name: &str, size: &str, date: &str| -> Result<String> {
        let id = t.treeview_insert(parent, "end", TreeItem { text: Some(name.into()), values: Some(format!("{{{}}} {}", size, date)), ..Default::default() })?;
        files.insert(id.clone(), format!("{}  {}", name, size));
        Ok(id)
    };
    let docs = t.treeview_insert("", "end", TreeItem { text: Some("Documents".into()), open: Some(true), ..Default::default() })?;
    let report = add(&docs, "Report.pdf", "1.2 MB", "2026-11-24")?;
    add(&docs, "Budget.ods", "88 KB", "2026-11-20")?;
    let pics = t.treeview_insert("", "end", TreeItem { text: Some("Pictures".into()), values: Some("{} 2026-11-18".into()), ..Default::default() })?;
    add(&pics, "beach.png", "2.4 MB", "2026-11-18")?;
    add("", "notes.txt", "4 KB", "Today")?;
    let info = ztk.label(&root, LabelOptions::default())?;
    info.w.class_add("muted")?;
    {
        let (t2, info) = (t.clone(), info.clone());
        t.bind("<<TreeviewSelect>>", Box::new(move |_, _| {
            if let Some(text) = t2.treeview_get_selection().ok().and_then(|row| files.get(&row).cloned()) {
                let _ = info.set(LabelOptions { text: Some(text), ..Default::default() });
            }
        }))?;
    }
    info.w.pack(Pack { side: Some(Side::Bottom), anchor: Some(Anchor::W), padx: Some(16), pady: Some(0), pady_bottom: Some(8), ..Default::default() })?;
    tree.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), padx: Some(8), pady: Some(8), ..Default::default() })?;
    t.treeview_set_selection(&report)?;
    t.focus()?;
    ztk.run();
    Ok(())
}
