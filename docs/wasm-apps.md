# Apps in Rust, Go, or JavaScript

A ztk window does not need an app in Tcl. ztk has `ztcl::wasm`, the WebAssembly engine of ztcl, so a program in a language that compiles to WebAssembly can make the widgets and get the events. The window is a native ztk window: the same widgets, the same renderer, and the same platform code as for a Tcl script.

The repository [ztk-wasm-demos](https://github.com/beetlebugorg/ztk-wasm-demos) has the proof: a hello app, a small spreadsheet, and a small vector drawing app, each written in Rust, in Go, and in JavaScript. One host script runs each of them. No app has Tcl code, and no app sends Tcl text.

## How it works

The Tk API is a WebAssembly interface: an import module with the name `tk`. A module calls typed functions, and no Tcl text crosses the boundary. One file, `tk.wit`, defines the 91 functions, and a script makes the import layer of each language from it.

| Part | In the interface |
|---|---|
| A widget, a canvas item, a variable, a font, a timer | A handle, one `i32` that the host gives. The module has no path name. |
| A widget class | One function for each class, with the parent: `tk.button(parent)`, `tk.entry(parent)`, `tk.canvas(parent)`. |
| An option | A typed call with the option as an enum: `tk.set_str`, `tk.set_int`, `tk.set_f64`, `tk.set_bool`, `tk.set_color`. A number goes as a number, and a color as `0xRRGGBBAA`. |
| A callback | `tk.on_command(widget, id)`, `tk.bind(widget, event, id)`, and `tk.after(ms, id)`. The host calls the export `app_event(id)`, and the module reads the event with `tk.event_x()`, `tk.event_y()`, and `tk.event_key()`. |
| The geometry | `tk.pack`, `tk.grid`, and `tk.place`, with numbers and enums. |
| The canvas | `tk.canvas_rect(canvas, x1, y1, x2, y2)` gives an item handle, and `tk.item_move`, `tk.item_coords_set`, and `tk.item_set_color` change it. |
| Each other Tk command | `tk.call(words)` with a list of words. A word needs no quoting. |

A library for each language puts these imports in the form of the language. This is the hello app in Rust, in Go, and in JavaScript:

```rust
let root = tk::root().title("Hello from Rust");
let msg = Label::new(root).text("Type a name.");
let name = Entry::new(root).width(24);
let greet = Button::new(root).text("Greet").on_click(move || {
    msg.text(&format!("Hello, {}, from Rust!", name.get()));
});
```

```go
msg := tk.NewLabel(root, tk.Opts{Text: "Type a name."})
name := tk.NewEntry(root, tk.Opts{Width: 24})
greet := tk.NewButton(root, tk.Opts{Text: "Greet", Command: func() {
	msg.SetText("Hello, " + name.Get() + ", from Go!")
}})
```

```js
const msg = new tk.Label(root, { text: "Type a name." });
const name = new tk.Entry(root, { width: 24 });
const greet = new tk.Button(root, { text: "Greet",
    command: () => msg.configure({ text: `Hello, ${name.value}, from JavaScript!` }) });
```

Run a module with the `ztk` program:

```sh
ztk rust-sheet.wasm
```

ztk has the host side of the interface: the `tk` functions and the table of the handles. A file with the extension `.wasm` on the command line is an app. ztk loads the module, gives it the imports of `tk`, and calls its export `app_init`.

A Tcl script can do the same with `ztk::wasm::run FILE`, for a window with a part in Tcl or for a test. `ztk::wasm::widget ID` gives the path of the widget that the module named with `set-id`, and `ztk::wasm::item CANVAS ID` gives a canvas item, so a script can read the widgets of the app and send events to them with `ztk::inject`:

```tcl
ztk::wasm::run hello.wasm
[ztk::wasm::widget name] insert end Tk
[ztk::wasm::widget greet] invoke
puts [[ztk::wasm::widget msg] cget -text]
```

The interface file is `src/library/wasm/tk.wit` of the ztk repository, and [the ABI](https://github.com/beetlebugorg/ztk/blob/main/docs/wasm/abi.md) has the core signature of each import and the exports of a module.

## The languages

| Language | Toolchain | Size of the spreadsheet module | Start |
|---|---|---|---|
| Rust | `rustc` with the target `wasm32-unknown-unknown` | 70 KB | 16 ms |
| Go | TinyGo with the target `wasm-unknown` | 75 KB | 15 ms |
| JavaScript | QuickJS, built for `wasm32-wasi` with `zig cc`. The engine and the script are one module. | 926 KB | 66 ms |

The sizes and the times come from the demo repository, measured with the released ztk 1.0.0-beta.3 on x86-64 Linux. The time is one headless run from the start of ztk to the first frame, and the same run with no module needs 4 ms.

## What a module can reach

A module has its linear memory and the imports of `tk`, which are the Tk commands of the interpreter of the window. The module gets no file, socket, or process of its own. The compute limit and the memory limit of the interpreter count the work of the module.

## Limits

- The checks of the demos (182, with clicks, drags, and typed text through `ztk::inject`) ran headless on x86-64 Linux, with the released ztk 1.0.0-beta.3. No check ran on macOS or on Windows.
- The interface has the widgets and the functions that the demo apps use, and a set of common ones. It does not have images, menus, the ttk widgets, text tags, or dialogs yet. `tk.call` reaches them.
- A typed call for each option is more calls than one script: the spreadsheet makes 406 calls at its start. Its start time is 16 ms.
- The interface is the interface of the demos. ztk has no fixed API for it yet, so it can change.
