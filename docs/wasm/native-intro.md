# Native screens of a phone

The import module `native` gives a WebAssembly app the screens of iOS and Android: a navigation stack, screens of labels, buttons, switches, and text fields, list screens, tabs, alerts, and the photo picker. Each function goes to a class of [`ztk::ios`](../commands/ios/README.md) or [`ztk::android`](../commands/android/README.md), so a module gets the views of a Tcl script, in the same sandbox.

Use `native` for the screens of a phone app: lists, forms, and settings that look and feel as the system does. Use [`tk`](abi.md) for a window that is the same on each platform, such as a canvas, a game, or an app for a desktop. One module can use both: it asks `platform()` at the start, and builds its window with `tk` when the answer is `none`.

[native.wit](../../src/library/wasm/native.wit) defines the interface, with the core form of each type of [tk.wit](../../src/library/wasm/tk.wit) ([the ABI of tk](abi.md)). `tools/wasm-tk-gen.py` writes this page, the glue of the host, and the import layer of Rust from that file.

## A first app

This app has a list of three plants in a navigation stack. A tap on a row pushes a screen with a switch and a button, and the button shows an alert. It is `examples/wasm/native-rust` of the ztk repository, where `src/native.rs` is the import layer from `tools/wasm-tk-gen.py`.

`Cargo.toml`:

```toml
[package]
name = "plants"
version = "0.1.0"
edition = "2021"

[lib]
crate-type = ["cdylib"]

[profile.release]
opt-level = "s"
lto = true
panic = "abort"
strip = true
```

`src/lib.rs`:

```rust
mod native;

use native::*;
use std::cell::Cell;

// The callbacks of the app: numbers that the app chooses.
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
            let a = alert("Saved", if on { "Water each day." } else { "No water." }, false);
            alert_button(a, "OK", ButtonRole::Default);
            alert_show(a, DONE);
        }
        DONE => pop(NAV.get()),
        _ => {}
    }
}

// Answers a question of the list screen.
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

// Pushes the screen of a plant.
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
```

The bindings of Go and JavaScript have no layer for `native` yet. A module in another language calls the core imports of [the reference](#reference) directly, with the rules of [the ABI of tk](abi.md).

## Build and run

Build the module:

```sh
rustup target add wasm32-unknown-unknown
cargo build --release --target wasm32-unknown-unknown
cp target/wasm32-unknown-unknown/release/plants.wasm .
```

A phone app starts with a Tcl script, so the app has a `main.tcl` of one line that runs the module from the folder of the app:

```tcl
ztk::wasm::run [file join [file dirname [info script]] plants.wasm]
```

Run it in the iOS Simulator on a Mac, or on an Android emulator or device, with the log of the app in the terminal:

```sh
ztk --ios main.tcl plants.wasm
ztk --android main.tcl plants.wasm
```

In the iOS Simulator, the list of plants, the screen of a plant after a tap on Basil, and the alert of the button Save:

| | The list | A plant | The alert |
|---|---|---|---|
| Light | ![A list screen Plants with the rows Basil, Fern, and Mint](../site/shots/ios-wasm-plants-list-light.png) | ![The screen Basil with the label Water this plant each day, a switch, and the button Save](../site/shots/ios-wasm-plants-detail-light.png) | ![An alert Saved with the text No water and the button OK, over the screen Basil](../site/shots/ios-wasm-plants-alert-light.png) |
| Dark | ![The same list in the dark mode of iOS](../site/shots/ios-wasm-plants-list-dark.png) | ![The same screen in the dark mode](../site/shots/ios-wasm-plants-detail-dark.png) | ![The same alert in the dark mode](../site/shots/ios-wasm-plants-alert-dark.png) |

`ztk bundle` makes the app for a store from the same two files ([iOS](../platforms/ios/README.md), [Android](../platforms/android/README.md)). On a desktop, `platform()` gives `none`: an app builds its window with `tk` there, and this example has no such part.

## How events work

A callback is a number that the module chooses. The host calls the export `app_event` with it, for a tap and for each question of a list. In `app_event`, `event_kind` gives the kind of the event, and `event_count`, `event_int`, and `event_str` give its words. The module answers a question with `answer_int`, `answer_str`, `answer_action`, or `cell_set` before `app_event` returns.

```text
  host (iOS or Android)                     module
  ---------------------                     ------
  the list shows        -- app_event(LIST) -->  event_kind() = rows
                        <-- answer_int(3) ---
  each row shows        -- app_event(LIST) -->  event_kind() = cell, event_int(1) = row
                        <-- cell_set(...) ---
  tap on "Basil"        -- app_event(LIST) -->  event_kind() = select: push a screen
  tap on "Save"         -- app_event(SAVE) -->  event_kind() = action: alert_show(a, DONE)
  tap on "OK"           -- app_event(DONE) -->  event_kind() = alert, event_str(1) = "OK"
```

The host never enters the module two times. A question that comes while the module runs, for example while `app_init` makes the list, gets the default answer, and the host asks again after the module returns.

| Event kind | Words | Answer |
|---|---|---|
| `action`, `changed`, `closed` | none | none |
| `alert` | the index of the button, its label | none |
| `picked` | the path of each file | none |
| `accessory` | the label of the button over the keyboard | none |
| `sections` | none | `answer_int`, default 1 |
| `rows` | the section | `answer_int`, default 0 |
| `title` | the section | `answer_str`, default empty |
| `cell` | the section, the row | `cell_set` for each field |
| `select` | the section, the row | none |
| `actions` | the section, the row | `answer_action` for each swipe action |
| `swiped` | the section, the row, the label of the action | none |
| `search` | the text of the search field | none |
| `movable` | the section, the row | `answer_int`: 1 or 0, default 0 |
| `move` | the section and the row of the start, then of the end | none |

The paths of `picked` are paths of the file commands of the app: in the root folder of the app, or the paths of the host in host mode.

## Handles and errors

1. A handle is a number from the host, and 0 is no view. `destroy` frees a view and the views in it. A screen that leaves its navigation stack, an alert after a tap, and a photo picker after a pick are free already.
2. A function that fails gives 0, false, or an empty value, and writes a line `native.NAME: MESSAGE` to the standard error of the host. `last_error` gives the message, and each other call clears it.
3. On a desktop and in the browser, `platform()` gives `none`, `has` gives false, and each function of a view fails with `no native screens on this platform`.
4. A check script finds a view by the name of `set_id` with [`ztk::wasm::view`](../commands/wasm/view.md), and drives it as a Tcl app.

## Platforms

| Kind | iOS | Android | Desktop and browser |
|---|---|---|---|
| `screen`, `list`, `navigation`, `tabs` | Yes | Yes | No |
| `label`, `button`, `switch`, `text-field`, `text-view`, `date-picker`, `stack` | Yes | Yes | No |
| `alert` (and the action sheet) | Yes | Yes | No |
| `photos` | Yes | Yes | No |
| `tk-screen` | Yes | No | No |

`has(kind)` gives the column of the platform. On Android, a tab symbol is a name of SF Symbols that ztk maps to an icon of Android.
