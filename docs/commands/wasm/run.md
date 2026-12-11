# `ztk::wasm::run`

Runs a WebAssembly module that uses the interface `tk` as a ztk app.

## Synopsis

```tcl
ztk::wasm::run ?-in FRAME? ?-compute UNITS? FILE
ztk::wasm::run -remote
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `FILE` | file name | | The module. The command reads it through a channel, so a file in the mount of a bundled app or below the root folder works. It gives the module the imports of `tk`, and the WASI imports with no folder, no clock, and no arguments when the module needs them. Then it calls the export `app_init`. |
| `-in FRAME` | path | `.` | The root of the app: its widgets go into the frame, and the title of the app goes to the toplevel of the frame. Each frame other than `.` holds its own app, with its own instance, memory, handles, events, and variables, so a window can hold any count of apps. The frame must exist and hold no app. When the frame is destroyed, its app ends, and the frame can hold a new app. |
| `-compute UNITS` | integer | none | The compute limit of each call of the module: `app_init` and each event. A call that goes past it stops with the error `compute limit reached`, and the widgets of the app stay. |
| `-remote` | flag | | Runs the module that `ztk https://HOST/FILE.wasm` downloaded, in the sandbox. No other option goes with it. |

The first call reads the host scripts of the interface and makes the commands [`ztk::wasm::widget`](widget.md) and [`ztk::wasm::item`](item.md).

## Return value

The result of the export `app_init`.

## Errors

| Error | When |
|---|---|
| `couldn't open "FILE": no such file or directory` | The file does not exist. |
| `malformed module: magic header not detected at byte 0` | The file is no WebAssembly module. |
| `ztk::wasm::run -remote: the program has no module of a URL` | `-remote` in a program that downloaded no module. |
| `wrong # args: should be "ztk::wasm::run ?-in frame? ?-compute units? file"` | No file, or an option with no value. |
| `bad option "X": must be -in or -compute` | An unknown option. |
| `bad window path name "FRAME"` | The frame of `-in` does not exist. |
| `"FRAME" has a WebAssembly app` | The frame of `-in` holds an app. |
| `expected a positive count of compute units but got "N"` | `-compute` is 0 or less. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes |
| macOS | Yes |
| Linux, Wayland | Yes |
| Linux, X11 | Yes |
| Web | No: the browser build has no `ztcl::wasm`. |
| iOS, Android | Yes |
| Headless | Yes |

## Example

```tcl
ztk::wasm::run hello.wasm
update
[ztk::wasm::widget name] insert end Tk
[ztk::wasm::widget greet] invoke
[ztk::wasm::widget msg] cget -text
```

Two apps in one window:

```tcl
frame .a
frame .b
pack .a .b -side left
ztk::wasm::run -in .a hello.wasm
ztk::wasm::run -in .b -compute 50000000 hello.wasm
[ztk::wasm::widget -in .b greet] invoke
```

The apps of `-in` share the device APIs of the program (the families of `ztcl:device`): the readings go to the last app that imports a family.

## See also

- [`ztk::wasm::widget`](widget.md), [`ztk::wasm::item`](item.md), [`ztk::inject`](../inject.md)
- [Apps in Rust, Go, C, or JavaScript](../../other-languages/README.md#test-an-app)
