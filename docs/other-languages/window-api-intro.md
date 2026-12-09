# The window API

The functions that an app in Rust, Go, C, or JavaScript calls to make a window and its widgets. ztk runs the app as a WebAssembly module, and the functions are its imports of the module `tk`. [tk.wit](../../src/library/wasm/tk.wit) defines it: the handles, the enums, and each function. `tools/wasm-tk-gen.py` writes this page, the glue of the host, and the import layer of each language from that file.

An app is a core WebAssembly module with one linear memory. No Tcl text goes from the app to the host: a widget is a handle, an option is a case of an enum, and a number is a number. The function `call` is for a Tk command that the interface does not have. It gets a list of words, and no word goes through the Tcl parser.

## Exports of the app

| Export | What it does |
|---|---|
| `memory` | The linear memory. |
| `app_init()` | Builds the widgets. The host calls it one time, after the instantiation. |
| `app_event(callback: i32)` | Runs a callback of the app. The app chooses the number when it gives the callback to `on_command`, `bind`, `bind_key`, `bind_sequence`, `item_bind`, or `after`. |
| `_initialize()` | Optional. The host calls it before `app_init`, for the setup of the runtime of the language. |

## The core form of the types

| Type of tk.wit | Core form |
|---|---|
| `s32`, `bool`, an enum, a handle | One `i32`. An enum is the number of its case. |
| `color` | One `i32`: `0xRRGGBBAA`. Alpha 0 is the empty color. |
| `f64` | One `f64`. |
| `string` parameter | Two `i32`: a pointer and a byte length. The text is UTF-8. |
| `list<f64>` parameter | Two `i32`: a pointer and a count of `f64` values. |
| `list<string>` parameter | Two `i32`: a pointer and a byte length. For each word: its byte length as a 32-bit little-endian number, then its UTF-8 bytes. |
| `string` result | Two more `i32` parameters: a pointer and a capacity in bytes. The `i32` result is the full byte length. The host writes at most the capacity, and keeps the full text for `result`. |
| `list<f64>` result | Two more `i32` parameters: a pointer and a capacity as a count. The `i32` result is the full count. The host writes at most the capacity. |

## Rules

1. A handle is a number from the host. The app has no path name of a widget. `destroy` frees the handle of a widget and of each widget in it. An item handle is valid for its canvas.
2. The host does not enter the module two times. An event that fires while the module runs (for example from `update`) waits in a queue of the host until the module returns.
3. The `event_*` functions give the fields of the event of the callback that runs.
4. The host writes only into the buffer of a result. The module owns its memory, so the interface needs no `alloc` export.
5. An error of Tk in a function writes a line to the standard error of the host. The function then gives 0 or an empty value.
6. `set_id` and `item_set_id` give a widget and an item a name. A check script finds them with these names: `[w NAME]` is the path of a widget, and `[item CANVAS NAME]` is an item.
