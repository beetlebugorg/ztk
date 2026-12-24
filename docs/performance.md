# Performance

The goal is a smooth frame at 60 frames per second or more. The plan sets a budget of 8 ms of CPU time for a frame at the 99th percentile in each bench case, and 4 ms for a frame with 1,000 widgets.

All numbers come from `zig build bench` with `ReleaseFast` on the development machine, an Intel Core i7-6700K, unless a row says otherwise. Other jobs shared the machine, so the times are higher than on a quiet machine. Run the cases yourself:

```sh
zig build bench -Doptimize=ReleaseFast
```

## Frame time

CPU milliseconds for one frame. Lower is faster.

| Case | Median | 99th percentile | Date |
|---|---|---|---|
| `frame-hover-1000`: the hover of one of 1,000 widgets | 0.66 | 0.85 | 2026-11-23 |
| `frame-text-1000`: a text change beside 1,000 widgets | 0.65 | 0.89 | 2026-11-23 |
| `anim-hover-1000`: a hover transition beside 1,000 widgets | 0.85 | 1.36 | 2026-11-24 |
| `ttk-hover-1000`: a `ttk::style map` hover on 1,000 `ttk` widgets | 0.87 | 1.04 | 2026-11-25 |
| `canvas-10000-scroll`: a canvas of 10,000 items scrolls | 1.05 | 1.52 | 2026-11-25 |
| `sheet-10000-scroll`: the spreadsheet with 10,000 rows scrolls | 0.75 | 5.20 | 2026-11-25 |
| `vector-10000-pan`: the vector tool with 10,000 shapes pans | 3.30 | 3.86 | 2026-11-25 |
| `scroll-wheel`: wheel steps on an entry beside 1,000 widgets | 5.08 | 7.23 | 2026-11-25 |
| `anim-1000`: 1,000 `ztk::animate` moves at once | 4.06 | 7.20 | 2026-11-24 |
| `type-entry`: one key in an entry | 0.028 | 0.036 | 2026-11-25 |
| `menu-open`: `tk_popup` of a menu of 20 entries beside 1,000 widgets, with the open move | 1.01 | 1.61 | 2026-11-25 |
| `sash-drag`: a drag of the sash of a `panedwindow` with 500 widgets in each pane, one motion for each frame | 0.88 | 1.00 | 2026-11-25 |
| `text-1mb-scroll`: a `text` widget with 1 MB of text (16,384 lines, `-wrap word`) scrolls by wheel steps from its middle | 0.43 | 0.72 | 2026-11-25 |
| `text-1mb-type`: one key in the middle of the same text, through the class bindings | 0.51 | 0.78 | 2026-11-25 |
| `tab-change`: a notebook of 3 tabs with 300 labels on each page changes its tab each 10 frames, with the slide and the fade | 0.29 | 0.56 | 2026-11-25 |

## Resize

`tclsh tools/resize-frame.tcl` makes the window of `bench/resize.tcl` with N widgets (rows of a toolbar, a column of links, and cards in a grid, nested three levels deep), and gives the window a new size for each of 300 frames. The time is `update` after `wm geometry`, in ms: the layout, the paint, the draw, and the copy or the present. The servers are private: Xvfb for X11, and a headless sway on the RTX 4070 for Wayland. ReleaseFast, 2026-11-29, Intel Core i7-6700K, load average 4 to 6 from other jobs. Each cell is grid, then pack.

| Widgets | Backend | p50 before | p99 before | p50 after | p99 after |
|---|---|---|---|---|---|
| 1,003 | Wayland, Vulkan | 13.4, 14.8 | 23.5, 27.2 | 1.20, 1.15 | 1.88, 1.70 |
| 1,003 | Wayland, CPU renderer | 22.8, 25.9 | 42.2, 46.5 | 9.39, 9.90 | 17.0, 12.3 |
| 1,003 | X11, CPU renderer | 24.2, 25.9 | 38.0, 46.3 | 9.50, 9.93 | 14.3, 12.9 |
| 4,994 | Wayland, Vulkan | 123, 134 (30 frames) | 210, 222 | 1.39, 1.51 | 2.05, 2.36 |
| 4,994 | Wayland, CPU renderer | 140, 146 (30 frames) | 213, 228 | 8.88, 9.45 | 10.8, 11.5 |
| 4,994 | X11, CPU renderer | 130, 136 (30 frames) | 247, 233 | 8.71, 9.94 | 10.8, 15.4 |

Before, 300 frames with 5,000 widgets on X11 did not end in 600 seconds. The cost was `wm geometry`. It looked for a text or a listbox with `-setgrid` with a walk of the tree in Tcl that took the rest of the list with `lrange` for each widget. That walk is quadratic: `perf record -e cycles:u` gave 85 % of the time to `memmove` under `wm`. The walk is now in Zig, and it runs a script only for each text and listbox. The paint also skips a widget outside the clip, with its children, and the X11 backend keeps its two images between frames. The draw of the CPU renderer is 7 to 9 ms of each frame with the CPU renderer: it draws the full window.

## Start, memory, and idle

| Measure | Result |
|---|---|
| Start to the first frame, headless | 1.6 ms |
| Start to the first frame, Wayland | 3.0 ms |
| Private memory of the demo on Wayland | 11.2 MB |
| An idle window | No frame and no wake-up: 0 frames in 5,000 ms |

## The render thread

The script runs on one thread and makes a scene: a list of quads. A render thread draws the scene. The render thread also moves transitions, keyframes, switches, the slider of a scale, and the thumb of a scrollbar by its own clock. So these motions continue while the script is busy. A window with no change draws no frame.

## On the web

`ztk.wasm` is 10.9 MB, or 3.8 MB with gzip (2026-12-21). It loads when the first live demo scrolls into view. In Node.js, a frame of the gallery at scale 2 had a median of 5.1 ms.

A canvas keeps the quads of each rectangle, oval, polygon, line, and arc from its last paint, with a key of its coordinates, its options, its colors, and the view. An item with the same key at the next frame adds the same quads with no new raster of its fill. A filled shape costs in proportion to its area, so this is the gain for a scene that mostly rests. In Node.js with no CPU renderer, a canvas of 1,224 items (17 large polygons, 67 small ones, 161 ovals, and 978 rectangles, 104,566 quads) where one small item moves at each frame took a median of 37.9 ms for a frame before the cache and 1.2 ms with it, on an M1 Mac (2026-12-02). A scroll or a zoom of the canvas changes the view, so it paints each shape again.

## Calls from C, Rust, and Go

A call of the C ABI with a typed path, such as `ztk_entry_get`, runs the code of the widget without converting to and from strings. Another call runs the widget command from the handle of the widget. A call from Go adds the crossing of cgo, about 25 ns, which `Batch` pays once for many calls. On an Apple M-series Mac (2026-12-07), with `go test -bench . -benchmem` in `bindings/go` on a ReleaseFast libztk, `cargo test --release --test bench -- --ignored --nocapture` in `bindings/rust`, and a C loop of 3,000,000 calls of each function. A getter of Rust gives an owned `String`, which is most of its time over C:

| Call | From C | From Rust | From Go | From Go, in a Batch of 100 |
|---|---|---|---|---|
| `ztk_entry_get` (`EntryGet`) | 6.5 ns | 31 ns | 48 ns | |
| `ztk_label_get_text` (`GetText`) | 15 ns | 40 ns | 56 ns | |
| `ztk_entry_set_cursor` (`EntrySetCursor`) | 24 ns | 32 ns | 59 ns | 38 ns |
| `ztk_label_set` with two options (`Set`) | 90 ns | 139 ns | 160 ns | 126 ns |

The calls of the geometry managers and of the canvas items got typed paths too (ztk PRs of Q242). The time of a call before them (main at a4daed1d) and after, on an Apple M1 Mac (2026-12-08), with the same commands, the bench files of today in both, 300,000 calls in Go and 1,000,000 in Rust, two runs each. From C, a loop of 500,000 calls; the loop of `coords` also formats its text with `snprintf`:

| Call | From C | From Rust | From Go |
|---|---|---|---|
| `ztk_pack` with `-side left -padx 2` (`Pack`) | 182 → 61 ns | 206 → 75 ns | 254 → 112 ns |
| `ztk_grid` with `-row`, `-column`, `-sticky nsew`, `-padx` (`Grid`) | 275 → 118 ns | 290 → 116 ns | 326 → 151 ns |
| `ztk_canvas_move` (`CanvasMove`) | 166 → 31 ns | 151 → 40 ns | 198 → 74 ns |
| `ztk_canvas_coords` with 4 numbers (`CanvasCoords`) | 306 → 216 ns | 229 → 131 ns | 251 → 154 ns |
| `ztk_canvas_set_item -fill` (`CanvasSetItem`) | 771 → 554 ns | 811 → 590 ns | 848 → 631 ns |

## Not measured yet

The frame rate on a real display, and the GPU path on a window. On Wayland the Vulkan renderer draws the window into dma-bufs.

## The sizes in a layout: `ztk::sizes`

`update idletasks` gives a script the sizes of its widgets, and it draws and shows the window, as in Tk. A script that says "Working ..." and then blocks needs that picture. A layout that only asks how high a text is does not, and on a slow computer each picture can cost 50 ms or more.

`ztk::sizes` is `update idletasks` with no picture. It runs the idle entries, the style, the layout, and the paint, with the scroll commands and the other scripts of a redisplay. After it, `winfo width`, `winfo reqheight`, and the count of a text are right. The loop draws the picture one time, when the script ends. So a layout can ask for sizes as often as it needs.

A script that must also run on Tk can ask: `if {[llength [info commands ztk::sizes]]} { ztk::sizes } else { update idletasks }`.
