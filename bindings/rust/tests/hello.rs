use ztk::*;

#[test]
fn hello() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    ztk.title("Hello").unwrap();
    let f = ztk.frame(&ztk.root(), FrameOptions { width: Some(200), height: Some(100), ..Default::default() }).unwrap();
    f.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() }).unwrap();
    let l = ztk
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
    assert!(ztk.eval(&["ztk::accessible", &l.w.path]).unwrap().contains("Greeting"));
    let e = l.set(LabelOptions { foreground: Some("not-a-color".into()), ..Default::default() }).unwrap_err();
    assert!(e.to_string().contains("not-a-color"), "{e}");
    ztk.update().unwrap();
    l.w.destroy().unwrap();
    assert_eq!(l.set(LabelOptions { text: Some("x".into()), ..Default::default() }).unwrap_err(), Error::Destroyed);
}

#[test]
fn command() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    ztk.command("greet", |args| match args {
        [name] => Ok(format!("Hello, {name}")),
        _ => Err("wrong # args: should be \"greet name\"".into()),
    });
    assert_eq!(ztk.eval(&["eval", "string toupper [greet {big world}]"]).unwrap(), "HELLO, BIG WORLD");
    match ztk.eval(&["greet"]) {
        Err(Error::Refused(m)) => assert!(m.contains("wrong # args")),
        r => panic!("{r:?}"),
    }
}

#[test]
fn from_interp() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    // A second app on the same interpreter, as a library of another
    // language makes it: its command is a command of the first app, and
    // its drop keeps the interpreter.
    {
        let other = unsafe { Ztk::from_interp(ztk.interp()) };
        other.command("twice", |args| Ok(args.concat().repeat(2)));
    }
    assert_eq!(ztk.eval(&["twice", "ab"]).unwrap(), "abab");
    assert_eq!(ztk.eval(&["set", "x", "1"]).unwrap(), "1");
}

#[test]
fn tk_alias() {
    use ztk::tk;
    let f: Fill = tk::Fill::Both;
    assert_eq!(f.word(), "both");
}
