# API layers

The audit of the API layers, the target design, and the plan are in ztcl: [docs/dev/api-layers.md](https://github.com/beetlebugorg/ztcl/blob/main/docs/dev/api-layers.md) (ztcl#2294). This page gives the part of ztk.

The target: each function of ztk is a typed Zig function in the core of ztk. Zig comptime makes its Tcl command, its export of the native API, and its slot of the C API of Tk from that one signature. No call builds Tcl words or script text to do its work.

The audit of ztk at `8fb2c37b`:

- The native API has 1,412 exported C functions in 92 files of `bindings/c/abi/` (30,537 lines that api-gen writes). 791 of them go to the option engine directly. 593 build Tcl words and run them through `Ui.run`, `Ui.runText`, `Ui.runWidget`, or `Ui.runWidgetText` (`src/abi.zig:218-260`). `src/abi_fast.zig` has a typed path for 10 of them.
- Each of 49 callbacks is a Tcl command `::ztk::abi::cbN` (`src/abi.zig:323`).
- The Zig API builds words too: `Widget.op` (`src/api/Widget.zig:43`) and `Widget.pack` (`:132`), and `pack.command` (`src/pack.zig:305`) parses them again.
- libztk: `Tk_CreateWindow` evaluates the text `frame PATH` (`src/libztk.zig:488-500`). Lines 194 and 300 evaluate script text. The group `last` (line 590) has `Tcl_CreateCommand`, which ztcl also has.

The steps of ztk, in the order of the plan of ztcl:

| Step | Issue | Estimate (h) | Change |
|---:|---|---:|---|
| 2 | #2245 | 3 | libztk with no script text, and no group `last`. |
| 5 | #2246 | 8 | The adapter `ztkCall`, and typed `pack`, `grid`, and `place`. |
| 7 | #2247 | 6 | Callbacks with a native target, with no `::ztk::abi::cbN` commands. |
| 12 | #2248 | 8 | The exports of the native API from the model at comptime. `bindings/c/abi/` goes. |
| 19 | #2249 | 8 | Typed `wm`, `winfo`, `focus`, and `clipboard`. |
| 20 | #2250 | 10 | Typed `bind`, `event`, `ztk::style`, and the other calls. `Ui.run` and `abi_fast.zig` go. |
| 21 | #2251 | 4 | The loop of ztk as an event source of ztcl. |

Each step keeps all counts: tests/libztk, the Tk suite, `tools/api-parity.tcl`, and `zig build bindings` with no change of the headers and the Go and Rust files.
