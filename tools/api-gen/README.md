# tools/api-gen: one API, written out in C, Go, and Rust

ztk has one native API, written in Zig in `src/api/`. This program reads it and writes the same API for the other languages: the C headers, the Go files, and the Rust files. The names, the options, and the comments then stay the same in each language, and nobody writes them by hand.

## How it works

Follow one option, `text` of the button:

1. `src/api/widgets/button.zig` declares the class `Button` with an options struct that has the field `text`. `src/api.zig` lists `Button` in `kinds`.
2. `zig build bindings` runs `main.zig`. `loadDocs` collects the doc comments of `src/api/`, and `style.zig` checks the names. A bad name stops the build here.
3. `model.zig` walks over `api.kinds` and the calls at compile time and gives one JSON value with every fact: the button, its option `text`, the type of the option, and its comment.
4. `templates.zig` starts a small Tcl interpreter and renders each template with that JSON. `templates/go/kind_gen.go.hbs` runs once for each widget, and gives `bindings/go/button_gen.go` with `ButtonOptions` and its field `Text`.
5. `godefault.zig` adds the Go functions of the default app, such as `NewButton`. `gocgo.zig` makes the Go files smaller, so that they compile faster.
6. `main.zig` writes the files and removes the generated files that it no longer makes.

The C functions are not written here. The header has `ztk_button_set`, and libztk makes the function at compile time in `src/abi_export.zig`, from the same model.

## Where to look

| To change | Open |
|---|---|
| A widget or its options | `src/api/widgets/`, and `kinds` in `src/api.zig`. This folder needs no change. |
| A call such as `pack` or `winfo` | `src/api/calls.zig` |
| The form of the generated Go, Rust, or C code | `templates/go/`, `templates/rust/`, `templates/c/` |
| A new output file | A template, and a line in `outputs` of `templates.zig` |
| A fact that no template can see yet | `model.zig` |
| The rules of the names | `style.zig`, with [api-style.md](../../docs/dev/api-style.md) |
| Calls in one trip into C | `batch.zig` |
| The commands with no native call | `coverage.tcl`, which lists them |

A template is Handlebars. The files with short names, such as `gcparams.hbs`, are parts that other templates include. `partials` in `templates.zig` lists them.

## What to watch out for

- **Do not edit a generated file.** The first line of each one says so. The files are not in git, and the next run writes them again. Change the template or `src/api/`.
- **The headers and `src/abi_export.zig` must agree.** The template writes a C struct, and `abi_export.zig` builds the same struct in Zig. A change of the order or the type of a field goes in both.
- **The numbers of the batch come from the order of the calls.** The header, the bindings, and libztk use one list. Build all of them after a change.
- **A new option reaches each language.** The field of some options has a `_` at its end, such as `type_` and `align_` in `src/api/types.zig`, and `tkName` in `common.zig` removes it for the name of Tk. A field with the name of a Rust keyword gets the prefix `r#` (`rid` in `calls.zig`).

## How to test it

```sh
zig build bindings
```

This step runs the unit tests of this folder, checks the names, and writes the files. Then test the bindings themselves ([bindings/](../../bindings/README.md)), and count the gaps:

```sh
zig-out/bin/ztk --headless --exit-after-frames 1 --allow file,channels,exec tools/api-parity.tcl check
```

## Read more

- [The design of the Zig API](../../docs/dev/zig-api.md) and [the layers of the API](../../docs/dev/api-layers.md).
- [The names of the native API](../../docs/dev/api-style.md).
- [The Zig API, and Go and Rust](https://beetlebug.org/ztk/zig-api/), for a person who writes an app.
