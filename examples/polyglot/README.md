# Polyglot: Tcl, Go, and Rust in one program

A small Markdown note: a window in Tcl, file work in Go, and fast counts in Rust, in one program with one interpreter. The folder has the example in two forms:

1. **A project** (`ztcl.project`): the window `main.tcl` is the app, and the folders `go` and `rust` are extensions that the build compiles and puts in the app. `ztk run --build-extensions`, `ztk test --build-extensions`, and `ztk bundle` build the extensions and load them before the script.
2. **A Go program that embeds ztk** (`embed/`): a Go main program links libztk and a Rust static library, and runs the same `main.tcl`.

![The window of the example](../../docs/site/shots/polyglot-light.png)

The script calls Go and Rust, and each calls back into the script. Go gives the text of a file to `app::loaded` and a line of status to `app::status`. Rust gives its counts to `app::stats`. Each change of the text asks Rust for the counts again.

- **Tcl** (`main.tcl`) makes the window: a file name, a text, and a line for each language, with its badge.
- **Go** has the commands `go::open`, `go::save`, and `go::files`.
- **Rust** has the command `rust::stats`, which counts the words, headings, links, and lines of code of the text and hashes it with FNV-1a.

## 1. The project

```sh
cd examples/polyglot
ztk run --build-extensions --allow file
ztk test --build-extensions --allow file
ztk bundle -o polyglot
```

The key `extensions` of `ztcl.project` names the folders `rust` and `go`. The build compiles each to WebAssembly (`cargo build --target wasm32-wasip1`, and `GOOS=wasip1 GOARCH=wasm go build`), puts the modules in the app with a first script, `ext/load.tcl`, and at the start each module registers its commands: `::rust::stats` and `::go::open`, `::go::save`, `::go::files`. A module whose sources did not change comes from the cache in `build/ext`. The modules run in the sandbox of the interpreter.

With the capability `file` of the project, the module of Go gets the current folder of the program as its WASI folder `/`, so `go::open`, `go::save`, and `go::files` work with relative paths. `ztk bundle` puts the modules in the program file, or in `ext.zip` of a macOS app folder. `tests/extensions.test` checks the Rust command, and the Go commands with a file that it writes and reads.

- `rust/src/lib.rs`: the function, `ztcl::commands!(stats)`, and `ztcl::eval` for the call back.
- `go/files.go`: `ztcl.Command` in `init`, and `ztcl.Eval` for the call back. It builds only for `wasip1`; `go/word.go` has the quoting, which `go test` checks on the host.

You need Rust with the target `wasm32-wasip1` (`rustup target add wasm32-wasip1`) and Go 1.24 or later. ztcl#2379 has the extensions of a project and the SDK of each language.

## 2. Embed ztk in a Go program

The Go program in `embed/` makes the app of ztk with the Go binding, adds the commands of Go with `App.Command`, and gives the interpreter to a Rust static library (`embed/rust/`), whose function `polyglot_rust_register` adds `rust::stats` with `Ztk::from_interp`. It then runs `main.tcl`. The code of Go and Rust runs outside the sandbox, as part of the program. Use this form for a Go program that has a window of ztk.

### Who calls whom

```
               embed/main.go (Go)
     ztk.New, app.Command, C.polyglot_rust_register
            |                          |
            | Eval main.tcl            | interp pointer
            v                          v
       main.tcl (Tcl)       embed/rust/src/lib.rs (Rust)
            |                          ^
            | go::open, go::save,      | rust::stats TEXT
            | go::files                |
            +--------> Go              +----- Tcl
            |                          |
            +----- app::loaded, app::status <-- Go (Eval)
            +----- app::stats <---------------- Rust (eval)
```

All three run on the main thread, in the one interpreter that `ztk.New` makes. A Go command and a Rust command are Tcl commands: the script calls them as it calls any other command.

### Build

You need Go 1.22 or later with cgo and a C compiler, Rust with cargo, and libztk: the SDK of a release (`ztk sdk install`), or a build of this repository.

#### Linux and macOS

With the SDK, in the folder `embed`:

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
cd examples/polyglot/embed/rust
ZTK_LIB_DIR=../../../../zig-out/lib cargo build --release
cd ..
PKG_CONFIG_PATH=../../../zig-out/lib/pkgconfig go build
./polyglot
```

`./polyglot NOTE.md` opens a file at the start.

#### Windows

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

### Test

`tests/polyglot.sh` in the root of the repository builds the Rust library and the Go program, runs the tests of the Rust library, and runs the program headless. In its check mode (the variable `POLYGLOT_CHECK`), the script saves a note through Go, opens it again through Go, lets Rust count it, and prints the line that each language put in the window. The test compares the lines with the expected lines. `tests/polyglot.sh shots` also writes the pictures `docs/site/shots/polyglot-light.png` and `polyglot-dark.png` at the scale 2: `ZTK_SCALE=2` gives the headless window of libztk the scale that the flag `--scale` gives the `ztk` program.

### Notes

- The interpreter of ztcl has its own current folder: `cd` in Tcl does not change the folder of the process, which Go uses. The script gives Go the names as they are, so start the program in the folder of your notes, or type a full name.
- The program reads `../main.tcl`, the window of the project form, or the file of `POLYGLOT_SCRIPT`: both forms run one script with the same command names.
- The Go method `App.Interp` and the Rust function `Ztk::from_interp` share the interpreter. `from_interp` does not delete the interpreter: the Go program does, in `Close`.
