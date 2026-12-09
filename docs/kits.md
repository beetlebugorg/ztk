# Programs, kits, and runtimes

ztk comes in several forms: a program, a kit for other languages, runtimes, and a web build. This page tells which one you need and how to get it. [ztcl](https://beetlebug.org/ztcl/kits/) has the same page for the Tcl interpreter.

## Which one do I need?

| I want to | I need | Get it with |
|---|---|---|
| Run a Tcl/Tk script | the `ztk` program | `brew install beetlebugorg/tap/ztk`, or the release archive ([Install](install.md)) |
| Ship a Tcl/Tk app for my computer | the `ztk` program, which is the runtime of its own platform | `ztk bundle` ([Install](install.md#an-app-in-one-file)) |
| Ship an app for another platform, a phone, or the web | the runtime of that target | `ztk runtime install TARGET`, or `ztk bundle` asks ([Runtimes](runtimes.md)) |
| Write an app in Go, Rust, or C | the libztk kit and a binding | `ztk sdk install`, then `eval "$(ztk sdk env)"` ([Go, Rust, or C](zig-api.md#start-an-app-in-go-rust-or-c)) |
| Write an app in Zig | the Zig package | `zig fetch --save git+https://github.com/beetlebugorg/ztk` ([Embed in Zig](embedding.md)) |
| Run a Python tkinter app on ztk | the wheel ztk-tkinter, which holds libztk | a build from source for now ([Python tkinter](python-tkinter.md), see [Gaps](#gaps)) |
| Put a ztk app in a web page | the web build | `npm install @beetlebug/ztk` ([On the web](web.md)) |
| Run Tcl with no window | ztcl, not ztk | [ztcl: programs, kits, and runtimes](https://beetlebug.org/ztcl/kits/) |

## The words

- A **program** is a file that you run: `ztk`, or `ztcl` for the interpreter alone.
- A **kit** is a set of files that you link into a program of your own in another language: the libraries, their headers, and a pkg-config file. `ztk sdk` is the command that gets the kit.
- A **binding** is the code of one language over a kit: the Go package `bindings/go` and the Rust crate in the kit.
- A **runtime** is a prebuilt `ztk` program of one target, which `ztk bundle` puts your scripts into.
- The **web build** is `ztk.wasm` and `ztk.js`, for a browser.

## The ztk program

The program runs a Tcl/Tk script in a window, and has the tools of ztk: `ztk bundle`, `ztk runtime`, `ztk sdk`, and the others of [The ztk program](cli.md). Each release has one archive for each platform:

| File | Platform |
|---|---|
| `ztk-VERSION-x86_64-linux-musl.tar.gz`, `ztk-VERSION-aarch64-linux-musl.tar.gz` | Linux, with no dependency on the C library of the system |
| `ztk-VERSION-x86_64-linux-gnu.tar.gz`, `ztk-VERSION-aarch64-linux-gnu.tar.gz` | Linux with glibc 2.28 or newer |
| `ztk-VERSION-x86_64-macos.tar.gz`, `ztk-VERSION-aarch64-macos.tar.gz` | macOS |
| `ztk-VERSION-x86_64-windows.zip` | Windows |

Each archive also has a file of debug symbols, `ztk-VERSION-TARGET.symbols.tar.gz`, which decodes a crash report ([Install](install.md#when-ztk-stops-on-an-internal-error)). Homebrew installs the same program.

## Runtimes

`ztk bundle` makes one app from your scripts. It copies a runtime and adds the scripts to the copy. The `ztk` program is the runtime of its own platform, so an app for the computer that you work on needs nothing more. For another target, `ztk runtime install TARGET` downloads the runtime and checks its signature, and `ztk bundle` asks before it downloads one.

The release has `ztk-runtime-VERSION-TARGET.gz` for each target: Linux, macOS, and Windows on each processor, iOS and the iOS Simulator, Android, and `web`. `ztk-runtimes-VERSION.json` lists them with their SHA-256, and `ztk-runtimes-VERSION.json.sig` signs the list. [Runtimes](runtimes.md) has the targets, the cache, and the checks.

## The libztk kit

The libztk kit is ztk in the form of the libraries of Tcl and Tk 8.6, `libtcl8.6` and `libtk8.6`, with the C ABI of the widgets (`ztk.h`), the headers, `ztk.pc` for pkg-config, and the Rust crate. A Go, Rust, or C app links it.

1. Get the kit: `ztk sdk install`. It downloads one archive of about 8 MB for your platform, checks it, and keeps it in the cache of your user.
2. Give the kit to your tools in each new shell: `eval "$(ztk sdk env)"`. It sets `CGO_LDFLAGS`, `PKG_CONFIG_PATH`, `ZTK_LIB_DIR`, `ZTK_SDK`, and `RUSTFLAGS`.
3. Build with `go build`, `cargo build`, or `cc` as usual.

A `go build` with no kit stops with `ld: library 'tcl8.6' not found`: do step 1 and step 2. ztk#1854 makes `go get` and `go build` work with no `ztk` program.

The release has the same kit as `libztk-VERSION-TARGET.tar.gz` for Linux and macOS, and `libztk-VERSION-x86_64-windows.zip`, for a computer with no `ztk` program. [Go, Rust, or C](zig-api.md#start-an-app-in-go-rust-or-c) has the steps for each language, and [Python tkinter](python-tkinter.md) has the wheel that makes the `_tkinter` of Python use libztk.

## The Zig package

A Zig app adds ztk as a package and builds it from source with its own `zig build`. It needs no kit. [Embed in Zig](embedding.md) has the steps.

## The web build

The package [`@beetlebug/ztk`](https://www.npmjs.com/package/@beetlebug/ztk) has `ztk.wasm`, the JavaScript module `ztk.js`, and the fonts. The runtime `web` of the release has the same files for `ztk bundle --target web`. [On the web](web.md) has the API.

## Gaps

You can get these forms only with a build from source today. A release file comes next:

| Form | Build command |
|---|---|
| The wheel ztk-tkinter for Python | `zig build libztk` and `tools/libztk/wheel.tcl` ([Python tkinter](python-tkinter.md#the-wheel-ztk-tkinter)) |
