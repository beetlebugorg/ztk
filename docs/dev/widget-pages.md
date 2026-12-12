# The shape of a widget page

The user asked on 2026-11-25 that each widget page be interactive. Each widget that a task adds from task 12 on gets this shape in its section of `docs/widgets/`. A later docs pass gives the older widgets the same shape and builds the overview grid.

1. A screenshot of the widget at one fixed size: 360 by 240 logical pixels, drawn at scale 2, so the PNG files are 720 by 480 pixels. Each widget has a light shot and a dark shot in `docs/site/shots`, with the names `widget-<name>-light.png` and `widget-<name>-dark.png`.
2. A short Tcl snippet that runs alone in a window of 360 by 240 logical pixels. The site shows it as a live demo that the reader can edit, next to the running widget, with the playground of `play/` (the ztk web build). The snippet is the first `tcl` block of the section.
3. The text of the section: the options, the behavior, the animations, and the additions of ztk.

The line `<!-- widget: NAME; shot: SCRIPT -->` before the block marks the snippet. The site build draws the shots from it (`tools/pictures.py`), and the plugin of the site (`docs/site/fm/ztk.tcl`) makes it a live snippet (`docs/site/live.js`). SCRIPT runs after the snippet for the shot only. Use `update` for a shot of the first frame, and `tests/docs-live.sh` then compares that shot with the first frame in the browser. The picture is the second frame; `frames: N;` before `shot:` takes frame N, for a shot that opens a dialog in an `after` script. A line `<!-- live -->` makes a live snippet with no shot. A field `needs: COMMAND ...` names the commands of the snippet that a program can lack: the Docs run makes its pictures with the last release, and a release without one of them makes no shot of the snippet, so a page of a new command builds before the next release. `tools/pictures.py` lists the pictures that it skips in `skipped.txt` of its folder, and the plugin drops a paragraph of the page that is only an image of one of them.

The same example in the native API is a program in each language in `examples/widgets/`: `c/NAME.c`, `zig/NAME.zig` (listed in `zig/main.zig`), `go/NAME/main.go`, and `rust/src/bin/NAME.rs`. The language menu of the page shows the program of its language in place of the Tcl code, and the live window keeps the Tcl version. Each program makes the same window as the snippet. `tools/widget-langs.tcl` builds each program, runs it with the headless backend, and compares its picture with the picture of the snippet:

```sh
zig build && zig build libztk && zig build widget-examples
TCL_INCLUDE=PATH zig-out/bin/ztk --headless --allow file,channels,exec,env tools/widget-langs.tcl
```

TCL_INCLUDE is the folder of `tcl.h` of Tcl 8.6, such as `packaging/libztcl/include` of ztcl. The check needs `go` and `cargo` for Go and Rust, and skips a language with no tool unless `-strict` is given. The job Bindings of the full CI run runs it with `-strict`, with the headers of the package `tcl8.6-dev`.

A snippet uses only the commands of ztk, packs or grids its widgets into `.`, and has no `exit`. It shows the widget in a state that a reader can try: a menu bar with a menu that opens, a list with rows.
