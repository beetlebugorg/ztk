//! A wasm app with the native screens of a phone: a navigation stack with
//! a list of three plants, a detail screen with a switch and a button,
//! and an alert. `native.rs` is the import layer of the module `native`,
//! from tools/wasm-tk-gen.py of ztk.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

mod native;

use native::*;
use std::cell::Cell;

/// The callbacks of the app: numbers that the app chooses.
const LIST: i32 = 1;
const SAVE: i32 = 2;
const DONE: i32 = 3;

const PLANTS: [&str; 3] = ["Basil", "Fern", "Mint"];

thread_local! {
    static NAV: Cell<i32> = const { Cell::new(0) };
    static LIST_VIEW: Cell<i32> = const { Cell::new(0) };
    static WATER: Cell<i32> = const { Cell::new(0) };
}

#[no_mangle]
pub extern "C" fn app_init() {
    // A desktop has no native screens: an app there builds a window with tk.
    if platform() == Platform::None {
        return;
    }
    let list = list_screen("Plants", ListStyle::InsetGrouped, LIST);
    set_id(list, "plants");
    let nav = navigation(list);
    LIST_VIEW.set(list);
    NAV.set(nav);
    show(nav);
}

#[no_mangle]
pub extern "C" fn app_event(callback: i32) {
    match callback {
        LIST => list_question(),
        SAVE => {
            let on = get_bool(WATER.get(), Opt::On);
            let text = if on { "Water each day." } else { "No water." };
            let a = alert("Saved", text, false);
            alert_button(a, "OK", ButtonRole::Default);
            alert_show(a, DONE);
        }
        DONE => pop(NAV.get()),
        _ => {}
    }
}

/// Answers a question of the list screen.
fn list_question() {
    match event_kind() {
        EventKind::Rows => answer_int(PLANTS.len() as i32),
        EventKind::Cell => {
            let name = PLANTS[event_int(1) as usize];
            cell_set(LIST_VIEW.get(), CellField::Text, name);
            cell_set(LIST_VIEW.get(), CellField::Accessory, "disclosure");
        }
        EventKind::Select => detail(PLANTS[event_int(1) as usize]),
        _ => {}
    }
}

/// Pushes the screen of a plant.
fn detail(name: &str) {
    let screen = screen(name);
    let label = add(screen, Kind::Label);
    set_str(label, Opt::Text, "Water this plant each day");
    let water = add(screen, Kind::Switch);
    set_id(water, "water");
    WATER.set(water);
    let save = add(screen, Kind::Button);
    set_str(save, Opt::Text, "Save");
    set_id(save, "save");
    on_command(save, SAVE);
    push(NAV.get(), screen);
}
