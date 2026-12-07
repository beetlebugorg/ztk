# The Zig API of ztk

The goal: a Zig API is the main entry point of ztk. The Tcl commands are a thin layer on top of it. The C ABI, Go, and Rust come from the same API. The docs show each API in four languages: Tcl (the default), Zig, Go, and Rust.

The model is the C layer of Tk. In C Tk, a widget is C code with a table of option specs (`Tk_OptionSpec`), and the Tcl command only turns words into calls of that code. ztk keeps that shape, in Zig: small types, one table of options for each widget, and no logic in the Tcl layer.

## Rules of the API

1. **No Tcl needed.** `ztk.Ui.init(gpa, .{})` makes the app. The app makes its own interpreter only when a script asks for one.
2. **The caller gives the allocator.** Each function that allocates takes it, or uses the allocator of the `Ui`.
3. **Errors are error unions.** No error text in a global, no panic on bad input.
4. **Typed handles.** `Button`, `Label`, `Canvas`, and the others wrap one `Widget`. A handle stays valid memory after `destroy`, and each call on it then gives `error.Destroyed`.
5. **Options are structs with defaults.** `try ui.button(parent, .{ .text = "OK", .on_press = .{ .f = onOk, .ctx = &state } })`. A change is `try b.set(.{ .text = "Cancel" })`: only the fields that are not null change.
6. **Callbacks are a function and a context.** `Callback(Event)` is `{ f: *const fn (ctx: ?*anyopaque, ev: Event) void, ctx: ?*anyopaque }`. Zig code can use `.from(&state, method)`.
7. **Accessibility is in each widget.** Each option struct has `.a11y = .{ .name, .description, .role }`. A widget with no visible text and no `.a11y.name` fails in a Debug build.
8. **Layout is one call.** `try w.pack(.{ .side = .top, .fill = .x })`, `try w.grid(.{ .row = 1, .column = 2 })`, and flex through the style classes.
9. **The Tcl command is generated.** A table of the fields of each option struct gives the option names of Tk (`text` gives `-text`), the parse, and `cget`. The Tcl layer has no logic of its own.

## One source, four languages

`src/api.zig` and `src/api/` hold the API. The C ABI is the C API of Tcl and Tk that libztk exports: Tcl/Tk 8.6 now, and Tcl 9.0, Tcl 9.1, and Tk 9 next (ztcl#1904, ztk#1517). ztk has no C ABI of its own.

`tools/api-gen.zig` (`zig build bindings`) reads `api.kinds` at comptime and writes the widget code of the bindings. The base of each binding is handwritten: it calls `Tcl_EvalObjEx` and `Tcl_CreateObjCommand`.

- `bindings/go/`: a Go package with cgo (`u.Label(parent, ztk.LabelOptions{Text: ztk.Ptr("OK")})`).
- `bindings/rust/`: a Rust crate with safe wrappers (`ui.label(&parent, LabelOptions { text: Some("OK".into()), ..Default::default() })?`).
- `docs/reference/zig/`: a reference page for each type, from the doc comments (later).

A new widget is one file in `src/api/widgets/`: `Handle("class", struct { ...options... })`, and one entry in `api.kinds`. `zig build bindings` then writes its Go and Rust code.

The bindings of WebAssembly guests (ztk-rust, ztk-go) keep their interface. They move to the same names in a later step.

## Docs

Each page of a widget has a `<!-- tabs -->` group with the tabs Tcl, Zig, Go, and Rust, in that order (`docs/site/tabs.js` keeps the choice from page to page). Each example runs in CI in each language. A new API goes in with its page in the same PR.

## The split of the work

| Part | Who |
|---|---|
| Core: `Ui`, `Window`, `Widget`, events, callbacks, layout, accessibility | L |
| The generator: C header, Go, Rust, the Tcl option table, the reference pages | L |
| Widgets, group 1: Button, Label, Entry, Check, Radio, Scale, Spinbox | M |
| Widgets, group 2: Listbox, Treeview, Notebook, Menu, Text, Canvas | M, after group 1 |
| macOS checks of each PR | M |

Each part goes in as small PRs, one or two widgets in each, with the docs. The core goes first, as a skeleton that compiles, so the widgets can start on it at once.
