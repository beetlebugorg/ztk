# `ztk::wasm::run`

Runs a WebAssembly module that uses the interface `tk` as a ztk app.

## Synopsis

```tcl
ztk::wasm::run ?-in FRAME? ?-compute UNITS? ?-interface {WIT PREFIX}? ?-sandbox BOOL? FILE|-data BYTES
ztk::wasm::run -remote
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `FILE` | file name | | The module. The command reads it through a channel, so a file in the mount of a bundled app or below the root folder works. It gives the module the imports of `tk`, and the WASI imports with no folder, no clock, and no arguments when the module needs them. Then it calls the export `app_init`. |
| `-in FRAME` | path | `.` | The root of the app: its widgets go into the frame, and the title of the app goes to the toplevel of the frame. Each frame other than `.` holds its own app, with its own instance, memory, handles, events, and variables, so a window can hold any count of apps. The frame must exist and hold no app. When the frame is destroyed, its app ends, and the frame can hold a new app. |
| `-compute UNITS` | integer | none | The compute limit of each call of the module: `app_init` and each event. A call that goes past it stops with the error `compute limit reached`, and the widgets of the app stay. |
| `-data BYTES` | bytes | | The bytes of the module, in place of `FILE`. |
| `-interface {WIT PREFIX}` | list | | Functions of your program for the module. `WIT` is the text of a WIT file with one `interface`, whose name is the import module. A call of the function `a-b` runs `PREFIX a-b ARGUMENT ...`, and its result goes back to the module. Give the option once for each interface. See [An interface of your program](#an-interface-of-your-program). |
| `-sandbox BOOL` | boolean | 0 | Takes every command from the interpreter that reaches outside of its window, as `-remote` does, before the module starts. It also takes its rights, such as those to read files and the environment, which a child has from its parent. In a guest (`-use` with a frame of the host) no other window opens either: no toplevel and no message box. The sandbox is the interpreter and not the module, so `-in` does not go with it. |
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
| `wrong # args: should be "ztk::wasm::run ?-in frame? ?-compute units? ?-interface {wit prefix}? ?-sandbox boolean? file\|-data bytes"` | No module, two of them, or an option with no value. |
| `bad option "X": must be -in, -compute, -data, -interface, or -sandbox` | An unknown option. |
| `bad window path name "FRAME"` | The frame of `-in` does not exist. |
| `"FRAME" has a WebAssembly app` | The frame of `-in` holds an app. |
| `expected a positive count of compute units but got "N"` | `-compute` is 0 or less. |
| `ztk has no type "TYPE" for an interface` | The WIT text uses a type that is not in the table below. |
| `a function of the interface NAME has a form that ztk does not read` | For example a type in a type, or a tuple. |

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

### An interface of your program

A program gives its plugins functions of its own with one line of WIT and one branch of a proc:

```tcl
set wit {
    package example:boat;
    interface boat {
        speed: func() -> f64;
        say: func(text: string);
        last-error: func() -> string;
    }
}
proc Boat {plugin function args} {
    switch -- $function {
        speed { return $::speed }
        say   { puts "$plugin: [lindex $args 0]" }
    }
}
```

Run code of a stranger in a child interpreter with a window in a frame of yours. The sandbox leaves it its widgets and the functions of the interface, and nothing else:

```tcl
frame .panel -container 1 -width 300 -height 200
pack .panel
update
interp create plugin
plugin eval [list set argv [list -use [winfo id .panel]]]
load {} Tk plugin
interp alias plugin boat {} Boat "Wind"
plugin eval [list ztk::wasm::run -sandbox 1 -compute 50000000 -interface [list $wit boat] -data $bytes]
```

| Type of WIT | Value in Tcl | Core arguments | Core result |
|---|---|---|---|
| `s32`, `u32`, `bool` | a number | one `i32` | one `i32` |
| `f64` | a number | one `f64` | one `f64` |
| `enum` | the name of the case | one `i32`, the number of the case | the same |
| `string` | a text | pointer, bytes | see below |
| `list<u8>` | bytes | pointer, bytes | see below |
| `list<f64>` | a list of numbers | pointer, count | see below |
| `list<string>` | a list | pointer, bytes. Each word is its length as a 32-bit little-endian number and its UTF-8 bytes | see below |

- `type NAME = TYPE;` gives a type another name.
- For a result with a pointer, the module passes a pointer and the room there as its last two arguments. The function gives the full length. With too little room, the module calls again.
- An error of the proc gives 0, or NaN for an `f64`, and goes to the standard error. A function with the name `last-error` gives its text, and your proc does not see that call.
- To tell the module something, run `ztk::wasm::event CALLBACK` in its interpreter. The module gets its export `app_event`.

## See also

- [`ztk::wasm::widget`](widget.md), [`ztk::wasm::item`](item.md), [`ztk::inject`](../inject.md)
- [Apps in Rust, Go, C, or JavaScript](../../other-languages/README.md#test-an-app)
