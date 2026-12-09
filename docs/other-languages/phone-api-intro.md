# The phone screen API

The functions that an app in Rust, Go, C, or JavaScript calls to show the native screens of iOS and Android. ztk runs the app as a WebAssembly module, and the functions are its imports of the module `native`. They give the app the screens of iOS and Android: a navigation stack, screens of labels, buttons, switches, and text fields, list screens, tabs, alerts, and the photo picker. Each function goes to a class of [`ztk::ios`](../commands/ios/README.md) or [`ztk::android`](../commands/android/README.md), so a module gets the views of a Tcl script, in the same sandbox.

<!-- figure: ios-wasm-plants-list | A list screen Plants with the rows Basil, Fern, and Mint, on iOS | The example on iOS -->
<!-- figure: android-wasm-plants-list | The same list screen Plants on Android | The same module on Android -->

Use `native` for the screens of a phone app: lists, forms, and settings that look and feel as the system does. Use [the window API](window-api.md) for a window that is the same on each platform, such as a canvas, a game, or an app for a desktop. One module can use both: it asks `platform()` at the start, and builds its window with `tk` when the answer is `none`.

[native.wit](../../src/library/wasm/native.wit) defines the interface, with the core form of each type of [tk.wit](../../src/library/wasm/tk.wit) ([the window API](window-api.md)). `tools/wasm-tk-gen.py` writes this page, the glue of the host, and the import layer of Rust from that file.

## Build and run the example

The app of the pictures is [examples/wasm/native-rust](../../examples/wasm/native-rust/src/lib.rs) of the ztk repository: a list of three plants in a navigation stack. A tap on a row pushes a screen with a switch and a button, and the button shows an alert. `src/native.rs` there is the import layer from `tools/wasm-tk-gen.py`.

1. Build the module in that folder:

   ```sh
   rustup target add wasm32-unknown-unknown
   cargo build --release --target wasm32-unknown-unknown
   cp target/wasm32-unknown-unknown/release/plants.wasm .
   ```

2. Bundle it. A phone app starts with a Tcl script, so the app has a `main.tcl` of one line that runs the module from the folder of the app:

   ```tcl
   `ztk::wasm::run` [file join [file dirname [info script]] plants.wasm]
   ```

   `ztk bundle` makes the app for a store from the two files ([iOS](../platforms/ios/README.md), [Android](../platforms/android/README.md)):

   ```sh
   ztk bundle -o Plants.apk --target aarch64-linux-android main.tcl plants.wasm
   ztk bundle -o Plants.app --target aarch64-ios main.tcl plants.wasm
   ```

3. Run it in the iOS Simulator on a Mac, or on an Android emulator or device, with the log of the app in the terminal:

   ```sh
   ztk --ios main.tcl plants.wasm
   ztk --android main.tcl plants.wasm
   ```

A tap on Basil and then on Save shows the alert:

<!-- figure: ios-wasm-plants-alert | An alert Saved with the text No water and the button OK, over the screen Basil, on iOS | iOS -->
<!-- figure: android-wasm-plants-alert | The same alert on Android | Android -->

On a desktop, `platform()` gives `none`: an app builds its window with `tk` there, and this example has no such part.

## The code

The module exports `app_init`, which builds the first screen, and `app_event`, which gets each callback. This is the start of `src/lib.rs`; [the whole file](../../examples/wasm/native-rust/src/lib.rs) has the answers of the list and the screen of a plant.

```rust
mod native;

use native::*;
use std::cell::Cell;

// The callbacks of the app: numbers that the app chooses.
const LIST: i32 = 1;
const SAVE: i32 = 2;
const DONE: i32 = 3;

thread_local! {
    static NAV: Cell<i32> = const { Cell::new(0) };
    static LIST_VIEW: Cell<i32> = const { Cell::new(0) };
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
```

The bindings of Go and JavaScript have no layer for `native` yet. A module in another language calls the core imports of [the reference](#reference) directly, with the rules of [the window API](window-api.md).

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
