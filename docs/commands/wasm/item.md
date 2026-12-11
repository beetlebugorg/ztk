# `ztk::wasm::item`

Gives the id of the canvas item that a WebAssembly app named with `item-set-id`.

## Synopsis

```tcl
ztk::wasm::item ?-in FRAME? CANVAS ID
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-in FRAME` | path | `.` | The frame of the app, from `ztk::wasm::run -in FRAME`. |
| `CANVAS` | text | | The name that the app gave the canvas with `set-id`. |
| `ID` | text | | The name that the app gave the item with `item-set-id`. |

The command exists after the first call of [`ztk::wasm::run`](run.md).

## Return value

The id of the item on the canvas of [`ztk::wasm::widget CANVAS`](widget.md).

## Errors

| Error | When |
|---|---|
| `key "CANVAS" not known in dictionary` | The app gave no widget the name `CANVAS`. |
| `no WebAssembly app in "FRAME"` | No app of `ztk::wasm::run -in` is in the frame. |
| `can't read "item_ids(PATH,ID)": no such element in array` | The canvas has no item of that name. |
| `invalid command name "ztk::wasm::item"` | No call of `ztk::wasm::run` came first. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes |
| macOS | Yes |
| Linux, Wayland | Yes |
| Linux, X11 | Yes |
| Web | No: the browser build has no `ztk::wasm::run`. |
| iOS, Android | Yes |
| Headless | Yes |

## Example

```tcl
ztk::wasm::run hello.wasm
catch {ztk::wasm::item board ball} msg
set msg
```

## See also

- [`ztk::wasm::run`](run.md), [`ztk::wasm::widget`](widget.md)
- [Apps in Rust, Go, C, or JavaScript](../../other-languages/README.md#test-an-app)
