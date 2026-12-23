# bindings: ztk from Go and Rust

With these folders, a Go or Rust program makes windows with ztk and needs no Tcl code. The program links libztk, the shared libraries of ztk, and calls C functions such as `ztk_button_create`.

| Folder | What it is |
|---|---|
| `go/` | The Go package `ztk`, with its own [README](go/README.md) for people who use it. `go/tk/` has the same names in a package `tk`. `go/cmd/ztk-sdk/` downloads the libraries. |
| `rust/` | The Rust crate `ztk`. |
| `c/` | The C headers. This folder is not in git, and `zig build bindings` makes it. |

**Most of the code is not here in a fresh checkout.** [tools/api-gen](../tools/api-gen/README.md) writes the types of the widgets from the Zig API. Git has only the handwritten part, so an editor shows errors until you run `zig build bindings`.

## How it works

Follow this Go line:

```go
b, err := ztk.NewButton(ztk.Root(), ztk.ButtonOptions{Text: ztk.Ptr("OK")})
```

1. `NewButton` is in the generated file `go/default_gen.go`. It calls the method of the default app in `go/button_gen.go`.
2. The method copies the options into a C struct. A field that is nil keeps its default value, and `ztk.Ptr` makes the pointer for a field that has a value.
3. It calls `ztk_button_create`. libztk has this function from `src/abi_export.zig`, which makes it from the same Zig API.
4. The call returns a handle, a number. The Go `Widget` keeps that number. After the widget is destroyed, a call on it gives `ErrDestroyed`.
5. A callback goes the other way. Go gives C a number for the function, and the handwritten code in `go/ztk.go` finds the function again when the click comes.

Rust has the same path with other names: `ztk.button(...)`, `rust/src/widgets/button.rs`, and `rust/src/lib.rs`.

## Where to look

| To change | Open |
|---|---|
| A widget, an option, or a call | `src/api/`. Each language then gets it. |
| The form of the generated code | The templates of `tools/api-gen/templates/` |
| The start of an app, the main loop, errors, callbacks | `go/ztk.go`, `rust/src/lib.rs` |
| Variables in Go | `go/var.go` |
| Methods with their own shape | `listbox`, `menu`, and `text` in `go/` and `rust/src/` |
| Many calls in one trip into C | `go/batch.go`, `rust/src/batch.rs` |
| How a program finds the libraries | The `#cgo` lines in `go/ztk.go`, and `rust/build.rs` |
| `ztk-sdk install` | `go/cmd/ztk-sdk/main.go` |

## What to watch out for

- **Do not edit or commit a generated file.** The first line names api-gen. Only the commit of a release tag has these files, so that `go get` and Cargo work.
- **The user interface stays on one thread.** `go/ztk.go` locks the main goroutine to the main thread. An app on another thread than the one that made it finds no window.
- **The level of Tcl must match.** libztk can have the interface of Tcl 9.1, the default, or of 8.6. Go reads the level from `ztk.pc` (or the build tag `tcl9`), and Rust from `ZTK_TCL_LEVEL` and the feature `tcl9` in `rust/build.rs`.
- **A new method goes in both languages.** A handwritten method in only one of them is a gap that `tools/api-parity.tcl` does not see.

## How to test it

From the top of the repository:

```sh
zig build bindings
zig build libztk
(cd bindings/go && PKG_CONFIG_PATH="$PWD/../../zig-out/lib/pkgconfig" go test ./...)
(cd bindings/rust && ZTK_LIB_DIR="$PWD/../../zig-out/lib" cargo test)
```

The tests run on the headless backend and open no window. `tests/go-sdk.sh` does the first steps of a new user with a published release, and `tests/polyglot.sh` puts Go, Rust, and Tcl in one program.

## Read more

- [The Zig API, and Go and Rust](https://beetlebug.org/ztk/zig-api/): how to use the bindings.
- [Programs and SDKs](https://beetlebug.org/ztk/sdks/): what a user downloads.
- [The design of the API](../docs/dev/zig-api.md) and [the gaps of the bindings](../docs/dev/binding-gaps.md).
- `examples/widgets/` has each widget example in each language.
