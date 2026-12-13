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

`src/api.zig` and `src/api/` hold the API. libztk exports two C ABIs: the C API of Tcl and Tk (Tcl/Tk 8.6 now, and Tcl 9.0, Tcl 9.1, and Tk 9 next: ztcl#1904, ztk#1517), and the native C ABI of ztk (`bindings/c/ztk.h`, `ztk_*`), which api-gen writes from `src/api/`.

Each kind of `src/api/widgets/` has every option of its class: `spec.Options(command, struct { ... })` (`src/api/spec.zig`) reads the option table of the class at comptime and adds a field for each option that the struct does not declare, with the type of its kind of value. A field whose name C, C++, Go, or Rust keeps gets a `_` (`class_`, `type_`, `default_`, `use_`); the Tk option and the names of the getters have no `_`. A ttk widget with a classic widget of the same name is `Ttk...` (`TtkButton`, `ttk_button`).

`src/api/calls.zig` lists the calls that are not options of a kind: `pack`, `grid`, `place`, `bind`, `event generate`, `focus`, `grab`, `wm`, `winfo`, the clipboard, the dialogs, the stylesheets and style classes (`ztk::style`, `ztk::class`, `ttk::style`), and the commands of the app such as `ztk::toast` and `ztk::has`. A call takes one value of each argument, so a command with a list of names is one call for each name, as `class_add`. Each call is a `Spec`: its Tk words (`head`), its name, its options struct (a struct of `types.zig`, such as `Pack`), its `Result` (void, text, an int, or a boolean), and its `target`: a widget, or the app (`.ui`), which is a method of `Ui` in Zig, `UI` in Go, and `Ui` in Rust. The first `positional` fields of the options are arguments of the function in each language, such as the sequence and the command of `bind`. The calls are in groups (`groups`), and api-gen writes one file for each group in each language: `bindings/c/ztk/GROUP.h`, `bindings/go/GROUP_gen.go`, and `bindings/rust/src/calls/GROUP.rs`. The name of a group is not the name of a kind, because they share the names of the files. A call with `once`, such as `after`, runs its callback one time: the script calls the command of the callback and then deletes it, and the delete frees the callback (`holdOnce` in Zig, `callbackOnce` in the C ABI). In the C ABI the delete calls the function of `ztk_set_release` with the data of the callback. `padx_right` and `pady_bottom` make the pad of two values of Tk (`-padx {16 0}`) with `padx` and `pady`.

`tools/api-gen/` (`zig build bindings`) reads `api.kinds` at comptime and writes the code of the bindings: one file for each kind and each language (`bindings/go/KIND_gen.go`, `bindings/rust/src/widgets/KIND.rs`, `bindings/c/ztk/KIND.h`), and the shared files of each language. libztk makes the C functions of the headers at comptime from the same model (`src/abi_export.zig`, ztk#2248). Each file comes from a Handlebars template of `tools/api-gen/templates/` (`c/`, `go/`, `rust/`, and `langs.json.hbs`): api-gen writes the model of the API as JSON (`tools/api-gen/model.zig`), and an interpreter of ztcl renders each template with `ztcl::template` (`tools/api-gen/templates.zig`). Change a template to change a file. Only `bindings/go/default_gen.go` comes from Zig code (`tools/api-gen/godefault.zig`), from the Go files of the templates. The doc comments of `src/api/` become the comments of each language. Each generated file starts with `Code generated by tools/api-gen.zig. DO NOT EDIT.`, and api-gen removes such a file when it no longer writes it. The files are not in git (ztk#2327): `zig build libztk` makes the headers in the cache, `zig build bindings` writes all of them into `bindings/`, and the tag of a release has them (`tools/release-tag.tcl`). The Go and Rust bindings make and set widgets, read options, and use variables through the native C ABI, with no Tcl text. Their handwritten base (`bindings/go/ztk.go`, `bindings/rust/src/lib.rs`) has the parts that are not native yet, such as `pack` and `grid`, on `Tcl_EvalObjEx`.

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
