# `ztk::wasm::widget`

Gives the path of the widget that a WebAssembly app named with its `id` option.

## Synopsis

```tcl
ztk::wasm::widget ?-in FRAME? ID
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-in FRAME` | path | `.` | The frame of the app, from `ztk::wasm::run -in FRAME`. |
| `ID` | text | | The name that the app gave the widget with `set-id`. |

The command exists after the first call of [`ztk::wasm::run`](run.md).

## Return value

The path of the widget, such as `.w2`.

## Errors

| Error | When |
|---|---|
| `key "ID" not known in dictionary` | The app gave no widget that name. |
| `no WebAssembly app in "FRAME"` | No app of `ztk::wasm::run -in` is in the frame. |
| `invalid command name "ztk::wasm::widget"` | No call of `ztk::wasm::run` came first. |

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
winfo class [ztk::wasm::widget greet]
```

## See also

- [`ztk::wasm::run`](run.md), [`ztk::wasm::item`](item.md)
- [Apps in Rust, Go, C, or JavaScript](../../other-languages/README.md#test-an-app)
