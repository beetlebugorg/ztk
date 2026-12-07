use ztk::*;

#[test]
fn hello() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    ui.title("Hello").unwrap();
    let f = ui.frame(&ui.root(), FrameOptions { width: Some(200), height: Some(100), ..Default::default() }).unwrap();
    f.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() }).unwrap();
    let l = ui
        .label(&f.w, LabelOptions {
            text: Some("Hello".into()),
            anchor: Some(Anchor::W),
            a11y: A11y { name: Some("Greeting".into()), ..Default::default() },
            ..Default::default()
        })
        .unwrap();
    l.w.pack(Pack { side: Some(Side::Top), padx: Some(4), ..Default::default() }).unwrap();
    assert_eq!(l.w.get("text").unwrap(), "Hello");
    assert_eq!(l.w.get("anchor").unwrap(), "w");
    assert!(ui.eval(&["ztk::accessible", &l.w.path]).unwrap().contains("Greeting"));
    let e = l.set(LabelOptions { foreground: Some("not-a-color".into()), ..Default::default() }).unwrap_err();
    assert!(e.to_string().contains("not-a-color"), "{e}");
    ui.update().unwrap();
    l.w.destroy().unwrap();
    assert_eq!(l.set(LabelOptions { text: Some("x".into()), ..Default::default() }).unwrap_err(), Error::Destroyed);
}

#[test]
fn command() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    ui.command("greet", |args| match args {
        [name] => Ok(format!("Hello, {name}")),
        _ => Err("wrong # args: should be \"greet name\"".into()),
    });
    assert_eq!(ui.eval(&["eval", "string toupper [greet {big world}]"]).unwrap(), "HELLO, BIG WORLD");
    match ui.eval(&["greet"]) {
        Err(Error::Refused(m)) => assert!(m.contains("wrong # args")),
        r => panic!("{r:?}"),
    }
}

#[test]
fn tk_alias() {
    use ztk::tk;
    let f: Fill = tk::Fill::Both;
    assert_eq!(f.word(), "both");
}
