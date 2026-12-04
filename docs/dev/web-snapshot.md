# ztk::snapshot and its commands in the web build (ztk#798)

The state of each command before the change, on 2026-12-04, from `tests/web-snapshot.sh` and a run of the same script in Node.js. Each command of the table runs in the module (`ztk.wasm`) and draws nothing in the page. `ztk::snapshot` and the captures of `ztk::debug mark` and `diff` draw the last scene of the toplevel with the CPU renderer of the module. So the renderer of the page (WebGPU, WebGL 2, or the CPU renderer of `ztk.js`) does not change their answers, and a worker with no page gives the same answers.

| Command | Desktop | webgpu | webgl2 | cpu | Web worker, no page |
|---|---|---|---|---|---|
| `ztk::snapshot PATH` | PNG as base64 | The same bytes | The same bytes | The same bytes | The same bytes |
| `image create photo -data [ztk::snapshot PATH]` | A photo | The same pixels | The same pixels | The same pixels | The same pixels |
| `ztk::tree ?PATH?` | The rows of the widgets | The same | The same | The same | The same |
| `ztk::debug geometry PATH` | A dict | The same | The same | The same | The same |
| `ztk::debug why`, `explain`, `sources`, `trace` | Text and dicts | The same | The same | The same | The same |
| `ztk::debug mark` and `diff` | A count of pixels, a box, and the changes of the tree | The same, after the fix below | The same | The same | The same |
| The MCP tools of `src/library/debug.tcl` (`ui_tree`, `ui_snapshot`, ...) | Lines on stdin and stdout of `ztk debug --mcp` | No stdin: a page calls `eval`, `picture`, and `widgets` of `ztk.js` | The same | The same | The module's `ztk_eval` |
| `app.snapshot()` of `ztk.js` | | The pixels of the canvas (`toDataURL`) | The same | The same | No canvas |

## What changed

- **A fix of the desktop:** `ztk::debug mark` and `diff` read the last scene before the render thread had drawn the frame of their flush. So on the desktop a mark could hold an older frame, and a diff counted the whole window. `ztk::snapshot` waited for the thread already. The captures of `mark` and `diff` wait for it now too. The web build has no render thread, and it had the right answer.
- **Two calls of `ztk.js`:** `picture(path)` gives the PNG of `ztk::snapshot` as a `Uint8Array`, and `widgets(path)` gives the rows of `ztk::tree` as objects. A test of a page asks ztk for its picture and its widgets with them, in place of the pixels of the canvas. `snapshot()` stays the capture of the canvas.
- **A test:** `tests/web-snapshot.sh` runs `tests/websnapshot/app.tcl` on the desktop, on a page with each renderer, and in a web worker, and compares each answer.

## Not in this change

- A file form of `ztk::snapshot`: the web build has no file system that a script writes. A script makes a photo with `image create photo -data`, and a page gets the bytes with `picture()` and can offer a download.
- The DOM of the page around the canvas, in one tree with the widgets: ztcl#1272.
