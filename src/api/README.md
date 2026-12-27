# The Zig API

This folder is the typed way to use ztk from code. A Zig program makes an app, widgets, and layout with structs and functions, and it needs no Tcl script. The same files are also the model from which the build makes the C, Go, and Rust bindings.

The entry point is [../api.zig](../api.zig), which gives each type its public name, such as `ztk.Ui` and `ztk.Label`.

## How it works

Follow one label from the page of the user guide:

```zig
const l = try ztk.Label.create(&ui, ui.root(), .{ .text = "Hello" });
try l.pack(.{ .padx = 4 });
```

1. [widgets/label.zig](widgets/label.zig) is one call of `Handle("label", ...)` with the options that need a type of their own.
2. At compile time, `spec.Options` in [spec.zig](spec.zig) reads the option table of the real label class and adds a field for each other option. So the API has the same options as the Tcl command.
3. `create` goes to `Ui.create` in [Ui.zig](Ui.zig). It makes a widget path, and `Widget.pairs` turns each field that is not null into an option pair, such as `-text Hello`. `widget.make`, which the Tcl command uses too, makes the widget.
4. `pack` is a call of [calls.zig](calls.zig). That list has everything that is not an option of a widget: layout, `bind`, `wm`, `winfo`, the clipboard, and the dialogs.

For another language, [../abi_export.zig](../abi_export.zig) makes a C function for each kind of widget and each call, and `tools/api-gen` writes the Go and Rust code from the same lists.

## Where to look

| To change | Open |
|---|---|
| The options with a special type of one widget, or its own methods | `widgets/NAME.zig`. `listbox.zig` is an example with methods. |
| The type that an option gets from the option table | `spec.zig` |
| A command that is not a widget option | `calls.zig`, with its options struct in `types.zig` |
| The start, the end, or the main loop of an app | `Ui.zig` |
| Methods that each widget has | `Widget.zig` and `Handle.zig` |
| The data that a callback gets | `event.zig` |
| How a C call reaches a function of the core | `adapt.zig` |

To add a widget: write its file in `widgets/`, add its class to `classOf` in `spec.zig`, and add its name and an entry in `kinds` in `../api.zig`. `Label` is the shortest example.

## What to watch out for

- **`Ui` must stay at its address.** Each `Widget` points to it, so declare it first and call `ui.init` on it. Do not return it by value.
- **A null field means "leave it alone".** `set` changes only the fields that you name.
- **A handle can outlive its widget.** A call then gives `error.Destroyed`. `error.Refused` means that Tk gave an error, and `ui.lastError()` has its text.
- **Copy a string that you want to keep.** The result of `get` or `cget` is valid until the next call on the `Ui`.
- **Doc comments here are public.** They become the comments of the C, Go, and Rust code.
- **Do not edit a generated binding.** Change this folder or a template of `tools/api-gen/templates/`, and run `zig build bindings`.

## Test it

```sh
zig build test -Dtest-filter="api:"
zig build bindings        # writes the Go, Rust, and C files
zig-out/bin/ztk --headless --exit-after-frames 1 --allow exec,webview tools/api-parity.tcl check
```

The tests are in [../tests/api.zig](../tests/api.zig) and [../tests/api2.zig](../tests/api2.zig). The second file also has the tests of the C ABI. The last command fails when a widget, an option, or a command of Tk has no form here and the gaps grow.

## Read more

- [The Zig API, and Go and Rust](https://beetlebug.org/ztk/zig-api/): the guide for users.
- [docs/dev/zig-api.md](../../docs/dev/zig-api.md): the rules of the API and how the bindings are made.
- [docs/dev/api-layers.md](../../docs/dev/api-layers.md): the plan to move more calls off Tcl words.
