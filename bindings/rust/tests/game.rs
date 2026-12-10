use std::cell::Cell;
use std::rc::Rc;
use ztk::*;

/// The ztk:: calls of a game loop, its generator, and a scene.
#[test]
fn game_and_scene() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    let steps = Rc::new(Cell::new(0));
    let s = steps.clone();
    ztk.game_loop(Box::new(move |_| s.set(s.get() + 1)), LoopOptions { rate: Some(60), ..Default::default() }).unwrap();
    ztk.game_pause().unwrap();
    ztk.game_step(3).unwrap();
    assert_eq!(steps.get(), 3);
    assert_eq!(ztk.game_time().unwrap(), 3);
    ztk.game_set_seed(7).unwrap();
    let a = ztk.game_random_int(1, 100).unwrap();
    ztk.game_set_seed(7).unwrap();
    assert_eq!(ztk.game_random_int(1, 100).unwrap(), a);
    let f = ztk.game_random().unwrap();
    assert!((0.0..=1.0).contains(&f));
    ztk.game_stop().unwrap();
    let p = ztk.scene_create(".sky", SceneOptions { width: Some("100".into()), height: Some("50".into()), ..Default::default() }).unwrap();
    let sky = ztk.window(&p);
    sky.scene_paint("#ffd27a", 1.0, 1.0, 5.0, 5.0).unwrap();
    assert!(sky.scene_info().unwrap().contains("items"));
}
