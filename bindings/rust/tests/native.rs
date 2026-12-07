// SPDX-License-Identifier: BSD-2-Clause
// The widgets go through the C ABI: create, set, the getters, a
// callback, a variable, and the message of a refusal.
use std::cell::Cell;
use std::rc::Rc;
use ztk::*;

#[test]
fn native_calls() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let n = Rc::new(Cell::new(0));
    let m = n.clone();
    let b = ui
        .button(
            &ui.root(),
            ButtonOptions { text: Some("Go".into()), width: Some(7), command: Some(Box::new(move |_| m.set(m.get() + 1))), ..Default::default() },
        )
        .unwrap();
    ui.eval(&[&b.w.path, "invoke"]).unwrap();
    assert_eq!(n.get(), 1);
    assert_eq!(b.get_text().unwrap(), "Go");
    assert_eq!(b.get_width().unwrap(), 7);
    b.set(ButtonOptions { state: Some(State::Disabled), ..Default::default() }).unwrap();
    assert_eq!(b.get_state().unwrap(), State::Disabled);
    let name = ui.variable(String::from("ada")).unwrap();
    let e = ui.entry(&ui.root(), EntryOptions { textvariable: Some(name.clone()), ..Default::default() }).unwrap();
    ui.eval(&[&e.w.path, "insert", "end", "!"]).unwrap();
    assert_eq!(name.get().unwrap(), "ada!");
    let s = ui.scale(&ui.root(), ScaleOptions { from: Some(0.0), to: Some(10.0), resolution: Some(0.5), ..Default::default() }).unwrap();
    assert_eq!(s.get_resolution().unwrap(), 0.5);
    let l = ui.label(&ui.root(), LabelOptions::default()).unwrap();
    match l.set(LabelOptions { foreground: Some("nocolor".into()), ..Default::default() }) {
        Err(Error::Refused(m)) => assert!(m.contains("nocolor"), "{m}"),
        r => panic!("{r:?}"),
    }
    ui.eval(&["destroy", &l.w.path]).unwrap();
    assert!(matches!(l.get_text(), Err(Error::Destroyed)));
}

#[test]
fn new_kinds() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let top = ui.toplevel(&ui.root(), ToplevelOptions { class_: Some("Tool".into()), ..Default::default() }).unwrap();
    assert_eq!(top.get_class().unwrap(), "Tool");
    let p = ui.progressbar(&top.w, ProgressbarOptions { maximum: Some(50.0), value: Some(20.0), ..Default::default() }).unwrap();
    assert_eq!(p.get_value().unwrap(), 20.0);
    let b = ui.ttk_button(&top.w, TtkButtonOptions { text: Some("OK".into()), ..Default::default() }).unwrap();
    assert_eq!(b.get_text().unwrap(), "OK");
    ui.canvas(&top.w, CanvasOptions::default()).unwrap();
    ui.treeview(&top.w, TreeviewOptions::default()).unwrap();
}

#[test]
fn word_callbacks() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let last = Rc::new(Cell::new(-1.0));
    let l2 = last.clone();
    let lb = ui
        .listbox(
            &ui.root(),
            ListboxOptions { height: Some(2), yscrollcommand: Some(Box::new(move |_, _, l| l2.set(l))), ..Default::default() },
        )
        .unwrap();
    lb.w.pack(Pack::default()).unwrap();
    ui.eval(&[&lb.w.path, "insert", "end", "a", "b", "c", "d"]).unwrap();
    ui.update().unwrap();
    assert_eq!(last.get(), 0.5);
    let e = ui
        .entry(
            &ui.root(),
            EntryOptions {
                validate: Some("key".into()),
                validatecommand: Some(Box::new(|_, v| !v.change.chars().any(|c| c.is_ascii_digit()))),
                ..Default::default()
            },
        )
        .unwrap();
    ui.eval(&[&e.w.path, "insert", "end", "ab7"]).unwrap();
    ui.eval(&[&e.w.path, "insert", "end", "c"]).unwrap();
    assert_eq!(ui.eval(&[&e.w.path, "get"]).unwrap(), "c");
}

#[test]
fn geometry() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let f = ui.frame(&ui.root(), FrameOptions::default()).unwrap();
    let l = ui.label(&ui.root(), LabelOptions { text: Some("a".into()), ..Default::default() }).unwrap();
    l.w.pack(Pack { side: Some(Side::Left), padx: Some(16), padx_right: Some(0), in_: Some(f.w.clone()), ..Default::default() }).unwrap();
    let info = |w: &str, opt: &str| ui.eval(&["eval", &format!("dict get [pack info {w}] {opt}")]).unwrap();
    assert_eq!(info(&l.w.path, "-padx"), "16 0");
    assert_eq!(info(&l.w.path, "-in"), f.w.path);
    l.w.pack_forget().unwrap();
    let g = ui.label(&f.w, LabelOptions::default()).unwrap();
    g.w.grid(Grid { row: Some(1), column: Some(2), ..Default::default() }).unwrap();
    f.w.grid_columnconfigure(2, GridLine { weight: Some(3), ..Default::default() }).unwrap();
    assert_eq!(ui.eval(&["grid", "columnconfigure", &f.w.path, "2", "-weight"]).unwrap(), "3");
    let p = ui.label(&ui.root(), LabelOptions::default()).unwrap();
    p.w.place(Place { relx: Some(0.5), anchor: Some(Anchor::Center), ..Default::default() }).unwrap();
    assert_eq!(ui.eval(&["eval", &format!("dict get [place info {}] -relx", p.w.path)]).unwrap(), "0.5");
}

#[test]
fn bind() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let l = ui.label(&ui.root(), LabelOptions { text: Some("click".into()), width: Some(20), height: Some(4), ..Default::default() }).unwrap();
    l.w.pack(Pack::default()).unwrap();
    ui.update().unwrap();
    let got = Rc::new(Cell::new((0, 0, 0)));
    let g = got.clone();
    l.w.bind("<Button-1>", Box::new(move |_, e| g.set((e.x, e.y, e.button)))).unwrap();
    l.w.event_generate("<Button-1>", EventGenerate { x: Some(5), y: Some(7), ..Default::default() }).unwrap();
    assert_eq!(got.get(), (5, 7, 1));
}

#[test]
fn commands() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let root = ui.root();
    let e = ui.entry(&root, EntryOptions { width: Some(12), ..Default::default() }).unwrap();
    e.w.pack(Pack::default()).unwrap();
    ui.update().unwrap();
    e.w.focus().unwrap();
    assert_eq!(ui.eval(&["focus"]).unwrap(), e.w.path);
    root.clipboard_clear().unwrap();
    root.clipboard_append("-copied").unwrap();
    assert_eq!(root.clipboard_get().unwrap(), "-copied");
    root.wm_title("Tools").unwrap();
    assert_eq!(ui.eval(&["wm", "title", "."]).unwrap(), "Tools");
    assert_eq!(e.w.winfo_class().unwrap(), "Entry");
    assert!(e.w.winfo_ismapped().unwrap());
    assert!(e.w.winfo_reqwidth().unwrap() > 0);
}

#[test]
fn app_calls() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let p = ui.toast("Saved", Toast { duration: Some(50) }).unwrap();
    assert_eq!(ui.eval(&["winfo", "class", &p]).unwrap(), "Label");
    ui.has("tray").unwrap();
    assert!(!ui.platform_os().unwrap().is_empty());
    assert!(!ui.platform_form().unwrap().is_empty());
    let b = ui.button(&ui.root(), ButtonOptions { text: Some("Go".into()), ..Default::default() }).unwrap();
    b.w.tooltip("Runs it").unwrap();
    let m = ui.menu(&ui.root(), MenuOptions { tearoff: Some(false), ..Default::default() }).unwrap();
    m.w.popup(10, 10).unwrap();
    ui.eval(&[&m.w.path, "unpost"]).unwrap();
}

#[test]
fn after() {
    use std::cell::Cell;
    use std::rc::Rc;
    let ui = Ui::new(Options { headless: true }).unwrap();
    let n = Rc::new(Cell::new(0));
    let (a, b, c) = (n.clone(), n.clone(), n.clone());
    ui.after(0, Box::new(move |_| a.set(a.get() + 1))).unwrap();
    ui.after_idle(Box::new(move |_| b.set(b.get() + 1))).unwrap();
    let id = ui.after(10000, Box::new(move |_| c.set(c.get() + 1))).unwrap();
    ui.after_cancel(&id).unwrap();
    ui.eval(&["after", "5", "set ::done 1"]).unwrap();
    ui.eval(&["vwait", "::done"]).unwrap();
    ui.update().unwrap();
    assert_eq!(n.get(), 2);
    // The data of the two that ran is free: only the clone of the canceled
    // one and n stay.
    assert_eq!(Rc::strong_count(&n), 2);
}

#[test]
fn style_calls() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let id = ui.style_add(".big { font-size: 30px; }").unwrap();
    assert!(id.starts_with("style"));
    ui.style_remove(&id).unwrap();
    ui.style_set_scheme("dark").unwrap();
    assert_eq!(ui.style_scheme().unwrap(), "dark");
    assert!(ui.style_set_scheme("purple").is_err());
    let b = ui.button(&ui.root(), ButtonOptions { text: Some("Go".into()), ..Default::default() }).unwrap();
    b.w.class_add("big").unwrap();
    assert_eq!(b.w.classes().unwrap(), "big");
    b.w.class_clear().unwrap();
    ui.ttk_style_configure("Big.TButton", "-foreground", "red").unwrap();
    assert_eq!(ui.ttk_style_lookup("Big.TButton", "-foreground").unwrap(), "red");
}

#[test]
fn var_watch() {
    use std::cell::Cell;
    use std::rc::Rc;
    let ui = Ui::new(Options { headless: true }).unwrap();
    let v = ui.variable(String::from("a")).unwrap();
    let n = Rc::new(Cell::new(0));
    let m = n.clone();
    let id = v.watch(Box::new(move |_| m.set(m.get() + 1))).unwrap();
    v.set("b".into()).unwrap();
    ui.eval(&["set", &v.name, "c"]).unwrap();
    assert_eq!(n.get(), 2);
    v.unwatch(&id).unwrap();
    v.set("d".into()).unwrap();
    assert_eq!(n.get(), 2);
}

#[test]
fn widget_methods() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let e = ui.ttk_entry(&ui.root(), Default::default()).unwrap();
    e.w.entry_insert("end", "hello world").unwrap();
    e.w.entry_delete("5", "end").unwrap();
    assert_eq!(e.w.entry_get().unwrap(), "hello");
    let c = ui.canvas(&ui.root(), Default::default()).unwrap();
    let id = c.w.canvas_create_item("oval", "0 0 10 10", CanvasItem { fill: Some("red".into()), ..Default::default() }).unwrap();
    c.w.canvas_itemconfigure(&id, "-fill", "blue").unwrap();
    assert_eq!(c.w.canvas_itemcget(&id, "-fill").unwrap(), "blue");
    let tv = ui.treeview(&ui.root(), Default::default()).unwrap();
    let top = tv.w.treeview_insert("", "end", TreeItem { text: Some("Docs".into()), ..Default::default() }).unwrap();
    let kid = tv.w.treeview_insert(&top, "end", TreeItem::default()).unwrap();
    assert_eq!(tv.w.treeview_children(&top).unwrap(), kid);
    let pb = ui.progressbar(&ui.root(), Default::default()).unwrap();
    pb.w.progressbar_step(25.0).unwrap();
}
