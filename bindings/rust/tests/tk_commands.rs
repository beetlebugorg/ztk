use ztk::*;

/// The calls of font, image, option, bindtags, and tk.
#[test]
fn tk_commands() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    let spec = FontSpec { size: Some(20), weight: Some("bold".into()), ..Default::default() };
    assert_eq!(ztk.font_create("big", spec).unwrap(), "big");
    assert_eq!(ztk.font_actual("big", "-weight").unwrap(), "bold");
    assert!(ztk.font_measure("big", "hello").unwrap() > 0);
    let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
    ztk.image_create_photo("dot", Photo { data: Some(png.into()), ..Default::default() }).unwrap();
    assert_eq!(ztk.image_width("dot").unwrap(), 1);
    ztk.option_add("*Label.background", "gray90").unwrap();
    let l = ztk.label(&ztk.root(), LabelOptions { text: Some("x".into()), ..Default::default() }).unwrap();
    assert_eq!(l.w.option_get("background", "Background").unwrap(), "gray90");
    l.w.bindtags_set("mytag all").unwrap();
    assert_eq!(l.w.bindtags_get().unwrap(), "mytag all");
    let name = ztk.tk_set_appname("demo").unwrap();
    assert_eq!(ztk.tk_get_appname().unwrap(), name);
}
