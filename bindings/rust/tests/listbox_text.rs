use ztk::*;

#[test]
fn listbox_and_text() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    let l = ztk.listbox(&ztk.root(), ListboxOptions { selectmode: Some(SelectMode::Multiple), ..Default::default() }).unwrap();
    l.insert(Index::End, &["red", "green", "blue"]).unwrap();
    l.select(Index::At(1), Index::End).unwrap();
    assert_eq!(l.size().unwrap(), 3);
    assert_eq!(l.selection().unwrap(), vec![1, 2]);
    assert_eq!(l.item(Index::End).unwrap(), "blue");
    let x = ztk.text(&ztk.root(), TextOptions { wrap: Some(Wrap::Word), ..Default::default() }).unwrap();
    x.insert("end", "one\ntwo").unwrap();
    assert_eq!(x.content().unwrap(), "one\ntwo");
    x.set_content("new").unwrap();
    assert_eq!(x.range("1.0", "1.2").unwrap(), "ne");
}

#[test]
fn listbox_calls() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    let l = ztk.listbox(&ztk.root(), ListboxOptions { height: Some(2), ..Default::default() }).unwrap();
    l.w.pack(Pack::default()).unwrap();
    for s in ["0", "1", "2", "3"] {
        l.w.listbox_insert("end", s).unwrap();
    }
    l.w.listbox_delete("0", "0").unwrap();
    assert_eq!(l.w.listbox_get("0").unwrap(), "1");
    ztk.update().unwrap();
    assert_eq!(l.w.listbox_yview().unwrap(), "0.0 0.6666666666666666");
    l.w.listbox_yview_scroll(1, ScrollUnit::Units).unwrap();
    assert_eq!(l.w.listbox_yview().unwrap(), "0.3333333333333333 1.0");
    l.w.listbox_yview_moveto(0.0).unwrap();
    assert_eq!(l.w.listbox_yview().unwrap(), "0.0 0.6666666666666666");
}
