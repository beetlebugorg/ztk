# Polyglot: Tcl, Go, and Rust in one program

A small Markdown note: a window in Tcl, file work in Go, and fast counts in Rust, in one process with one interpreter.

![The window of the example](../../docs/site/shots/polyglot-light.png)

- **Tcl** (`main.tcl`) makes the window: a file name, a text, and a line for each language, with its badge.
- **Go** (`main.go`) is the main program. It makes the app of ztk, adds the commands `go::open`, `go::save`, and `go::files`, gives the interpreter to Rust, and runs `main.tcl`.
- **Rust** (`rust/`) is a static library with a C ABI. Its function `polyglot_rust_register` adds the command `rust::stats`, which counts the words, headings, links, and lines of code of the text and hashes it with FNV-1a.

The script calls Go and Rust, and each calls back into the script with `Eval`. Go gives the text of a file to `app::loaded` and a line of status to `app::status`. Rust gives its counts to `app::stats`. Each change of the text asks Rust for the counts again.

## Who calls whom

```
                   main.go (Go)
     ztk.New, app.Command, C.polyglot_rust_register
            |                          |
            | Eval main.tcl            | interp pointer
            v                          v
       main.tcl (Tcl)          rust/src/lib.rs (Rust)
            |                          ^
            | go::open, go::save,      | rust::stats TEXT
            | go::files                |
            +--------> Go              +----- Tcl
            |                          |
            +----- app::loaded, app::status <-- Go (Eval)
            +----- app::stats <---------------- Rust (eval)
```

All three run on the main thread, in the one interpreter that `ztk.New` makes. A Go command and a Rust command are Tcl commands: the script calls them as it calls any other command.

## Build

You need Go 1.22 or later with cgo and a C compiler, Rust with cargo, and libztk: the SDK of a release (`ztk sdk install`), or a build of this repository.

### Linux and macOS

With the SDK:

```sh
eval "$(ztk sdk env)"
cd rust && cargo build --release && cd ..
go build
./polyglot
```

With a build of this repository, from its root:

```sh
zig build bindings
zig build libztk
cd examples/polyglot/rust
ZTK_LIB_DIR=../../../zig-out/lib cargo build --release
cd ..
PKG_CONFIG_PATH=../../zig-out/lib/pkgconfig go build
./polyglot
```

`./polyglot NOTE.md` opens a file at the start.

### Windows

Use the GNU target of Rust, so that the Go linker of MinGW-w64 can read the library:

```sh
rustup target add x86_64-pc-windows-gnu
cd rust
cargo build --release --target x86_64-pc-windows-gnu
copy target\x86_64-pc-windows-gnu\release\libpolyglot_rust.a target\release\
cd ..
go build
```

Put the folder `bin` of the SDK on `PATH` to run `polyglot.exe`.

The steps for macOS and Windows are not checked yet: `tests/polyglot.sh` runs on Linux.

## Test

`tests/polyglot.sh` in the root of the repository builds the Rust library and the Go program, runs the tests of the Rust library, and runs the program headless. In its check mode (the variable `POLYGLOT_CHECK`), the script saves a note through Go, opens it again through Go, lets Rust count it, and prints the line that each language put in the window. The test compares the lines with the expected lines. `tests/polyglot.sh shots` also writes the pictures `docs/site/shots/polyglot-light.png` and `polyglot-dark.png` at the scale 2: `ZTK_SCALE=2` gives the headless window of libztk the scale that the flag `--scale` gives the `ztk` program.

## Notes

- The interpreter of ztcl has its own current folder: `cd` in Tcl does not change the folder of the process, which Go uses. The script gives Go the names as they are, so start the program in the folder of your notes, or type a full name.
- There is no `ztcl.project`: the main program is Go, and `ztcl build` makes a program of Tcl only.
- The Go method `App.Interp` and the Rust function `Ztk::from_interp` share the interpreter. `from_interp` does not delete the interpreter: the Go program does, in `Close`.
