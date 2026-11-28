# Apps in Rust, Go, or JavaScript

A ztk window does not need an app in Tcl. ztk has `ztcl::wasm`, the WebAssembly engine of ztcl, so a program in a language that compiles to WebAssembly can make the widgets and get the events. The window is a native ztk window: the same widgets, the same renderer, and the same platform code as for a Tcl script.

The repository [ztk-wasm-demos](https://github.com/beetlebugorg/ztk-wasm-demos) has the proof: a hello app, a small spreadsheet, and a small vector drawing app, each written in Rust, in Go, and in JavaScript. One Tcl host script of 96 lines runs each of them. No app has Tcl code of its own.

## How it works

A module sends Tk commands as text, and it gets each event as a call:

| Direction | Function | What it does |
|---|---|---|
| The module calls the host | `env.tk_eval(ptr, len)` | Runs the text in the memory of the module as a Tcl script, such as `button .b -text Go`. |
| The module calls the host | `env.tk_result(ptr, cap)` | Copies the result of the last command, or the arguments of an event, into the memory of the module. |
| The host calls the module | `app_init()` | Builds the widgets, one time. |
| The host calls the module | `app_event(id, len)` | Runs the callback with the number `id`. A `-command` option or a `bind` script names it with `wasm_event ID`. |

A small library for each language hides the pointers. This is the hello app in Rust:

```rust
#[no_mangle]
pub extern "C" fn app_init() {
    tk::eval("label .msg -text {Type a name.}");
    tk::eval("entry .name -width 24");
    let greet = tk::on(|_| {
        let name = tk::eval(".name get");
        tk::eval(&format!(".msg configure -text {}", tk::quote(&format!("Hello, {name}!"))));
    });
    tk::eval(&format!("button .greet -text Greet -command {{{greet}}}"));
    tk::eval("pack .msg .name .greet -padx 16 -pady 8");
}
```

Run a module with the host script of the demos:

```sh
ztk host/run.tcl dist/rust-sheet.wasm
```

## The languages

| Language | Toolchain | Size of the spreadsheet module |
|---|---|---|
| Rust | `rustc` with the target `wasm32-unknown-unknown` | 76 KB |
| Go | TinyGo with the target `wasm-unknown` | 79 KB |
| JavaScript | QuickJS, built for `wasm32-wasi` with `zig cc`. The engine and the script are one module. | 895 KB |

The sizes and the start times come from the demo repository, measured on x86-64 Linux. A headless run of the Rust spreadsheet needs 229 ms from the start of ztk to the first frame, and the same run with no module needs 71 ms.

## What a module can reach

A module has its linear memory and the imports that the host script gives it. With the host script of the demos, that is the Tk commands of the interpreter of the window. The module gets no file, socket, or process of its own. The compute limit and the memory limit of the interpreter count the work of the module.

## Limits

- The checks of the demos (144, with clicks, drags, and typed text through `ztk::inject`) ran headless on x86-64 Linux, with ztk 1.0.0-beta.3. No check ran on macOS or on Windows.
- Each call of `tk_eval` passes a text, and Tk makes a command from it. An app that sends a command for each small change pays that cost. The demos send the commands of one redraw as one script.
- The interface is the interface of the demos. ztk has no fixed API for it yet, so it can change.
