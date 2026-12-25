# `ztk::wasm::worker`

Gives the script that makes a thread a host of WebAssembly modules with no window.

## Synopsis

```tcl
ztk::wasm::worker
```

A slow module in the main thread holds up the window. In a thread of its own it does not. One module can have both parts: a panel, which `app_init` starts in a window, and a part for the thread, which another export starts.

## Return value

The script, for `thread::create`. The thread then has two commands:

| Command | Description |
|---|---|
| `ztk::wasm::run ?-start NAME? ?-compute UNITS? ?-interface {WIT PREFIX}? -data BYTES` | Runs the module, and calls its export `NAME`, or `app_init`. The other options are those of [`ztk::wasm::run`](run.md). |
| `ztk::wasm::event CALLBACK` | Calls `app_event(CALLBACK)` of the module. An event that comes while the module runs waits until it returns. |

The module gets its interfaces and nothing else of the program. A function of `tk` or `native` is there, so the module loads. A call of it does nothing, gives 0, and writes a line to the standard error. `PREFIX` is a command of the thread. It can ask the main thread with `thread::send`.

## Errors

| Error | When |
|---|---|
| `wrong # args: should be "ztk::wasm::worker"` | The command got an argument. |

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

The program needs the capabilities `thread` and `channels`.

## Example

```tcl
# ztk --allow file,channels,thread example.tcl
proc boat {what args} { return 7 }
set worker [thread::create "[ztk::wasm::worker]
    proc boat args { thread::send [thread::id] \[list boat {*}\$args\] }
    thread::wait"]
thread::send $worker [list ztk::wasm::run -start work_init -compute 1000000 -interface [list $wit boat] -data $module]
thread::send -async $worker [list ztk::wasm::event 1]
```

## See also

- [`ztk::wasm::run`](run.md)
