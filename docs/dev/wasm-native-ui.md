# Native screens for a WebAssembly app: the design

A WebAssembly app reaches Tk through the import module `tk` (`src/library/wasm/tk.wit`, [Apps in Rust, Go, C, or JavaScript](../other-languages/README.md)). A Tcl script on a phone also has the native screens of `ztk::ios` and `ztk::android` ([native-mobile-ui.md](native-mobile-ui.md)). This page is the design of the import module `native`, which gives those screens to a WebAssembly app. Then an app in Rust, Go, or another language that compiles to WebAssembly has the same native UI as a Tcl script.

## Decisions

1. **One interface for both platforms.** The two Tcl APIs have the same classes, options, and requests, because Android loads the scripts of `src/native/ios/` with the namespace `ztk::android` (`src/native/command.zig`). So `native` has one set of functions. `platform()` gives `ios`, `android`, or `none`, and `has(kind)` gives false for a kind that the platform does not have. Android has no `tk-screen`. A module checks `has` and builds another screen.
2. **The package of `tk`.** `native.wit` has `package ztk:tk@0.1.0` and `interface native`. The two interfaces change together, and one version number covers both.
3. **The core form of `tk`.** The module is a core WebAssembly module. Each function is one core import `native.NAME`, and each type has the core form of tk.wit: a handle is one `i32`, a string is a pointer and a length, and a string result is a buffer and a capacity. `tools/wasm-tk-gen.py` reads both files, so the parser and the binding generators are the same. A WIT `resource` and `result<_, string>` need the component model, which ztk does not use (tk.wit gives the reason). In their place, a handle is an `i32` from the host, and an error is the rule of tk: the function gives 0, false, or an empty value, writes a line to the standard error, and keeps the message for `last-error`.
4. **No second implementation of views.** The host is Tcl (`src/library/wasm/native.tcl`). Each function calls a class, a method, or a command of `ztk::ios` or `ztk::android`. The classes send the requests of `_view` to the backend, as for a Tcl script. The host adds only a table of handles, the alerts before `alert-show`, and the subclass of `ListScreen` that asks the module for its rows.
5. **The sandbox.** The module gets the views of a Tcl script and no more. The interface has no path of the host: the event `picked` gives the paths of the file commands of the app, as `ztk::ios::photos` gives them to a script (`src/native/paths.zig`). A module from a URL has no file capability, so it cannot read those files.
6. **A desktop.** The namespace exists only with a backend that has native views. On a desktop and in the browser, `platform()` gives `none`, and each function of a view fails with `no native screens on this platform`. A module then builds its window with `tk`.

## Events

The `tk` interface calls the export `app_event(callback)` of the module, and the module reads the fields of the event with `event-*` imports. `native` uses the same export and the same rule: the host does not enter the module two times, and an event that fires while the module runs waits in the queue of `host.tcl`.

| Source | How the module gives the callback | Event kind |
|---|---|---|
| A button, a switch, a date picker, Return in a text field, a tap on a tab | `on-command` | `action` |
| A change of the text of a text field or a text view | `on-change` | `changed` |
| A screen that leaves its navigation stack | `on-close` | `closed` |
| A button over the soft keyboard | `on-accessory` | `accessory` |
| A tap on a button of an alert | `alert-show` | `alert` |
| The files of the photo picker | `photos` | `picked` |
| The questions of a list screen | `list-screen` (the source) | `sections` to `move` |

`event-kind()` gives the kind, and `event-count()`, `event-int(i)`, and `event-str(i)` give the words. docs/other-languages/phone-api.md has the words of each kind.

A list screen needs an answer at once. The fake and the real backends ask `ztk::ios::_query`, and the class runs its method `rows`, `cell`, and the others. The subclass of the host calls `app_event` with the source callback, and the module answers with `answer-int`, `answer-str`, `answer-action`, and `cell-set` before it returns. A question that comes while the module runs gets the default of the class, and `ztk::wasm::native::Flush` reloads the list after the module returns.

## The functions

`native.wit` has 42 functions:

| Group | Functions |
|---|---|
| The platform | `platform`, `has`, `last-error`, `result` |
| Screens | `screen`, `list-screen`, `tk-screen`, `navigation`, `tabs`, `tab-add`, `show`, `show-tk`, `push`, `pop`, `add`, `destroy`, `set-id` |
| Options | `set-str`, `set-int`, `set-bool`, `get-str`, `get-int`, `get-bool`, with the enum `opt` |
| Callbacks | `on-command`, `on-change`, `on-close`, `on-accessory`, `event-kind`, `event-count`, `event-int`, `event-str` |
| Lists | `reload`, `cell-set`, `answer-int`, `answer-str`, `answer-action` |
| Text input | `focus`, `blur` |
| Alerts and photos | `alert`, `alert-button`, `alert-show`, `photos` |

Each class of `ztk::ios` has a function. The methods for tests (`invoke`, `invokeSearch`, `invokeMove`, `tapAccessory`) stay out of the interface: a check script calls them on the object of [`ztk::wasm::view`](../commands/wasm/view.md). `searchText` and `screens` are also out. A module has the text of the search in the event `search`, and it keeps its own list of screens.

## Tests

The phone backends do not build on a desktop, and no unit test runs UIKit or the Android framework. The headless backend has fake native views for the tests (`src/platform/headless_native.zig`): with `Harness.initNative("ios")` or `initNative("android")`, the core loads the classes in that namespace, and each request of `_view` adds one line to a log. The fake answers `send`, `pop`, `reload`, `select`, `swipe`, `press`, `pick`, `search`, and `move` as a tap does: it queues the event or asks the question.

`src/tests/wasmapp.zig` runs `tests/wasm/native.wasm`, the app of `examples/wasm/native-rust`, on the fake views and checks the log of requests: the list screen in a navigation stack, the cells of a reload, the detail screen of a row, the switch, the alert, and the pop. Other tests check a desktop (`none`, and the error of each view), Android (the photo picker and no Tk screen), and a question while the module runs.

No phone, Simulator, or emulator ran the app yet. A run in the iOS Simulator and on an Android emulator is open work.

## Not in this version

- The JavaScript binding of `native`. The C file of QuickJS has the names `imp_NAME` of `tk`, and a second file needs other names.
- A function of the methods for tests and of `searchText`.
