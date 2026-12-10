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
