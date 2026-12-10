use ztk::*;

/// The ztk:: calls of the photos, the animations, and the flex layout.
#[test]
fn photo_animate_flex() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
    ztk.image_create_photo("dot", Photo { data: Some(png.into()), ..Default::default() }).unwrap();
    ztk.image_create_photo("big", Photo::default()).unwrap();
    ztk.photo_resize("dot", "big", 4, 3, ResizeArgs::default()).unwrap();
    assert_eq!(ztk.image_width("big").unwrap(), 4);
    let l = ztk.label(&ztk.root(), LabelOptions { text: Some("fade".into()), ..Default::default() }).unwrap();
    let id = l.w.animate("-background", "red", AnimateArgs { duration: Some(1000), ..Default::default() }).unwrap();
    assert!(ztk.animate_info().unwrap().contains(&id));
    let f = ztk.frame(&ztk.root(), FrameOptions::default()).unwrap();
    f.w.flex_container(FlexBox { gap: Some("8".into()), ..Default::default() }).unwrap();
    let item = ztk.label(&f.w, LabelOptions { text: Some("item".into()), ..Default::default() }).unwrap();
    item.w.flex_item(FlexItem { grow: Some(1.0), ..Default::default() }).unwrap();
}
