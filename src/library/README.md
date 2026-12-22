# The Tcl part of ztk

Some of ztk is easier to write in Tcl than in Zig: dialogs, small Tk procs that old scripts call, and tools such as the observe panel. Those scripts are here. The build puts them into the program, so an installed ztk has no library folder.

## How it works

Follow `tk_messageBox -message "Save?"`. At the start of an app, [../dialogs.zig](../dialogs.zig) evaluates [dialogs.tcl](dialogs.tcl), which defines the command. A platform with a native message box shows that one. On the others, the call makes a toplevel of the class `Dialog` with ordinary labels and buttons, sets a grab, and waits in `vwait`. On a backend with one window, the dialog is a frame in the middle of the main window. A button writes the answer to a variable. The wait ends, the script deletes the window, and the caller gets the answer.

A Zig file loads each script, with `@embedFile`. Some run at the start of an app, and others at the first call of their command.

| Script | Loaded by | What it is |
|---|---|---|
| `tk.tcl` | `../cmds.zig`, at the start | The Tk names and procs that scripts expect: `tk_version`, `tk_focusNext`, `selection`, `tk_setPalette`, `tk::TextInsert`. |
| `dialogs.tcl`, `xmfbox.tcl` | `../dialogs.zig`, at the start | The message, color, and file dialogs, and the Motif file dialog. |
| `combobox.tcl` | `../ttk/combobox.zig`, at the start | The drop-down window of `ttk::combobox` in the themes of Tk. |
| `textmenu-mac.tcl`, `textmenu-win.tcl` | `../widgets/textmenu.zig` | The right-click menu of text on macOS and Windows. |
| `scene.tcl`, `game.tcl`, `pdfview.tcl` | `../scenecmd.zig`, `../game/game.zig`, `../pdfview.zig`, at the first call | `ztk::scene`, `ztk::game view`, and `ztk::pdfview`. |
| `debug.tcl` | `../debug.zig` | The short answers of `ztk::debug` and the tools of `ztk --mcp`. |
| `permissions.tcl` | `../runperm.zig` | The permissions dialog of `ztk run`. |
| `top/` | `../main.zig` | The panel of `ztk top`. |
| `code_claude.tcl` | `../main.zig` | The window of the coding harness, a terminal with a side panel. |
| `tklib/` | `../cmds.zig` | The files of `tk_library`: the console. |
| `wasm/` | `../wasmapp.zig`, at the first app | The functions of ztk that a WebAssembly app can import. |

## What to watch out for

- **Build again after an edit.** The program has a copy of each script from the build.
- **Procs of `tk.tcl` are stubs until the first call.** A `proc` at the start of a line is replaced by a small stub, and the real one is defined when a script calls it. `../cmds.zig` finds the end of the proc by counting braces, so an unpaired brace in it needs a backslash.
- **Two glue files are generated.** Do not edit `wasm/glue.tcl` or `wasm/native-glue.tcl`. Change `wasm/tk.wit` or `wasm/native.wit` and run `python3 -I tools/wasm-tk-gen.py`.
- **A script of the user runs in the same interpreter.** Private names go in `::ztk::priv`. In a namespace that has a proc with the name of a Tk command, write the Tk command with `::`, as `wasm/tk.tcl` does.
- **`top/top.tcl` shows data from another process.** Show such a value only as text. It must never reach `eval`, `subst`, or a widget path.
- **Tk 8.6, 9.0, and 9.1 share `tk.tcl`.** `info tclversion` picks the branch.

## Test it

| Part | Command |
|---|---|
| Dialogs | `zig build test -Dtest-filter="dialogs:"` |
| File dialog | `tests/file-dialog.sh` |
| `ztk::debug` | `zig build test -Dtest-filter="debug:"` |
| WebAssembly apps | `zig build test -Dtest-filter="wasm app:"` |
| `ztk top` | `tests/top.sh` |
| `tk.tcl` against the tests of Tk | `tclsh tools/tksuite.tcl` |

## Read more

- [Dialogs](https://beetlebug.org/ztk/widgets/dialogs/), [`ztk::scene`](https://beetlebug.org/ztk/commands/scene/), and [`ztk::pdfview`](https://beetlebug.org/ztk/commands/pdfview/): the user pages.
- [docs/dev/wasm-apps.md](../../docs/dev/wasm-apps.md) and [docs/dev/observe.md](../../docs/dev/observe.md): the designs of `wasm/` and `top/`.
