use ztk::*;

/// The calls of the pictures of the drawing API: fills and strokes,
/// rects, texts, images, states, and pictures inside pictures.
#[test]
fn draw_calls() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    assert_eq!(ztk.draw_create("dot").unwrap(), "dot");
    ztk.draw_fill("dot", "M 0 0 h 4 v 4 h -4 Z", DrawFill { color: Some("green".into()), ..Default::default() }).unwrap();
    assert_eq!(ztk.draw_create("p").unwrap(), "p");
    ztk.draw_push("p", DrawPush { transform: Some("1 0 0 1 4 0".into()), clip: Some("0 0 40 40".into()), opacity: Some(0.5) }).unwrap();
    ztk.draw_rect("p", 0.0, 0.0, 10.0, 6.0, DrawRect { color: Some("blue".into()), radius: Some("2".into()), smooth: Some(true), borderwidth: Some(1.0), bordercolor: Some("black".into()), ..Default::default() }).unwrap();
    ztk.draw_text("p", 0.0, 20.0, "Hi", DrawText { font: Some("TkDefaultFont".into()), ..Default::default() }).unwrap();
    ztk.draw_image("p", "none", 0.0, 0.0, 4.0, 4.0, DrawImage { nearest: Some(true), ..Default::default() }).unwrap();
    ztk.draw_picture("p", "dot", DrawPicture { transform: Some("2 0 0 2 0 0".into()) }).unwrap();
    ztk.draw_pop("p").unwrap();
    assert!(ztk.draw_rect("none", 0.0, 0.0, 1.0, 1.0, DrawRect::default()).is_err());
    let info = ztk.eval(&["ztk::draw", "info", "p"]).unwrap();
    assert_eq!(ztk.eval(&["dict", "get", &info, "commands"]).unwrap(), "6");
    assert_eq!(ztk.draw_names().unwrap(), "dot p");
}
