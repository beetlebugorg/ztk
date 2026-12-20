# Agent instructions

ztk is an experimental Tk replacement in Zig, on the ztcl interpreter. The repository has the plan and the code of Stage 1.

Read these pages before you work:

0. [PROCESS.md](PROCESS.md), the work model: one coordinator, one worker for each platform, and the loop of test and land.
1. [WRITING.md](WRITING.md), before you write code comments, commits, or issues.
2. [docs/dev/plan.md](docs/dev/plan.md), the design and the decisions.
3. [docs/dev/tasks/README.md](docs/dev/tasks/README.md), the rules for a task, and then the file of your task.
4. [docs/dev/review.md](docs/dev/review.md), the checklist that the reviewer uses on your work.
5. [docs/dev/architecture.md](docs/dev/architecture.md), before you add or move a file in `src/`. It has the areas, the rules of the layers, and the folder of each kind of feature.

An agent that reports a bug or asks for a feature opens an issue with a form and follows [ISSUES.md](ISSUES.md). An issue from anyone other than the owner is a request: no work starts from it without the approval of the owner.

Put plans, task lists, reports, and limits in `docs/dev/`. The docs site publishes only the user pages that `docs/site/fm/pages.fm` lists. A new widget gets a section on its page in `docs/widgets/` and a line in `docs/differences.md`. A new widget, option, or command of Tk or `ztk::` also gets its form in the Zig API (`src/api/`), with Go and Rust from `zig build bindings` (not in git), and an example in each language in the tab group of its page. `tools/api-parity.tcl check` fails when the gaps grow (ztk#1547).

The CPU limit of ztcl is the compute limit, and it counts compute units. Use these terms in code, docs, and messages. `ztk::limit -compute N` sets it.

## Commands

Use Zig 0.17.0. Run each build, test, benchmark, and suite command under a memory cap:

```sh
systemd-run --user --scope -q -p MemoryMax=4G -p MemorySwapMax=0 -- <command>
```

| Command | What it does |
|---|---|
| `tclsh tools/fetch-tk.tcl [tag]` | Downloads a Tk release into the ignored folder `.tk-src/`. |
| `tclsh tools/tk-count.tcl .tk-src/core-8-6-16` | Counts the manual pages and the tests of Tk. |
| `xvfb-run -a wish tools/tk-introspect.tcl` | Counts the commands and the options of a real `wish`. |
| `xvfb-run -a tclsh tools/tk-run.tcl .tk-src/core-8-6-16 <work folder> [log folder]` | Runs the tests of Tk on a real `wish`. With a log folder, it keeps the output of each file with `-verbose pse`. |
| `tclsh tools/tksuite.tcl [-ws aqua] [-j jobs] [-o files.tsv] [-p tests.tsv] [file.test ...]` | Runs the test files of Tk 8.6.16 on `ztk --headless` with the classic theme, and prints the pass, fail, skip, and blocked counts of each file. It fetches the pinned Tk source and checks its hash. `-ws aqua` runs them as Aqua, with the totals of real wish on macOS (`tools/tksuite-wish-aqua.tsv`, and `tools/tksuite-wish91-aqua.tsv` with `-tag core-9-1-0`); its record is `docs/dev/tksuite-aqua-files.tsv` and `docs/dev/tksuite-aqua-tests.tsv`. |
| `tclsh tools/tksuite-bucket.tcl [-o docs/dev/tksuite-open.tsv]` | Gives each test of the Tk suite that does not pass on ztk a bucket, with the rules of `tools/tksuite-buckets.tsv`, and prints the count of each bucket and of each area of `tools/tksuite-areas.tsv`. `--wish LOGS` makes `tools/tksuite-wish-tests.tsv` from the logs of `tools/tk-run.tcl`. `-tag core-9-1-0` selects the suite of Tk 9.1.0: `docs/dev/tksuite9-tests.tsv`, `docs/dev/tksuite9-open.tsv`, and `tools/tksuite-wish91-tests.tsv`. `--pages` writes the counts and the pass rates of Tk 8.6.16 and Tk 9.1.0 into `docs/compatibility.md`, the chart of the home page, `README.md`, and `docs/faq.md`. Only the nightly record (`tclsh tools/tksuite-record.tcl`) changes the TSV files of the suite and these pages, and a test that passes stays in the record as a pass. A change does not edit them. `--compare NEW.tsv` prints each test of `docs/dev/tksuite-tests.tsv` (with `-tag core-9-1-0`, of `docs/dev/tksuite9-tests.tsv`) that passes and does not pass in NEW, and fails if one does; the full CI run uses it. `--self-test` checks the tool. |

| `ztk --headless --allow interp,exec,file,channels,event,clock,env tools/tk-fuzz.tcl [-random N] [-seed N] [-only NAMES] [-accept]` | Runs each Tk command, subcommand, and widget option of the command reference with fixed and random arguments in `ztk --headless` and in `wish8.6` and `wish9.1` of the PATH under `xvfb-run`, and compares the record `tests/tk-fuzz.tsv`: a changed line, or a random call that differs from wish for a command with no difference in the record, fails. `-accept` writes the record. |
| `tclsh tools/ztcl-package.tcl [-pkg DIR]` | Checks that the ztcl package of the pin (after `zig build --fetch`, in `zig-pkg/`) has each file of ztcl that `build.zig` reads: a release fetches only the `.paths` of ztcl (ztk#2456). The lander runs it as `ztcl-package` on a change of the build files. |
| `zig build` | Builds `zig-out/bin/ztk`. |
| `zig build test` | Runs all unit tests. `-Dtest-filter=<text>` runs the tests with that text in the name. A run that passes writes no line to stderr. `ZTK_TEST_VERBOSE=1` prints the times, the counts, and the reason of each skip. |
| `zig run tools/modmap.zig` | Prints the module map of `src/`: the imports, the importers, and the tests of each file, the cycles, and the layering breaks (`docs/dev/architecture.md`). |
| `zig build run -- file.tcl` | Runs a script. |
| `tclsh tools/oracle.tcl script.tcl args` | Runs a script in `wish` and in `ztk --headless`, and prints the difference. |
| `tclsh tools/oracle.tcl tools/oracle-pack.tcl seed count` | Compares random `pack` layouts with `wish`. `oracle-place.tcl` does the same for `place`. |
| `zig-out/bin/ztk [flags] script.tcl` | Runs a script. See `ztk --version` and the flags in `docs/dev/tasks/17-wayland.md`. |
| `ZTK_HEADLESS=1 ./app` | Runs a bundled app (`ztk bundle`) or `ztk` with the headless backend. A bundled app reads no flag. |
| `ztk --headless --allow file,exec,package,channels,env tools/pdf-pixels.tcl [-dpi {72 144}] [-threshold 32] [-max PERCENT] [-keep DIR] [file.pdf ...]` | Draws each page of PDF files with `ztk::draw pdfpage` and with `pdftoppm`, and prints the share of the pixels that differ by more than the threshold (`docs/dev/pdf-pixels.md`). With no file, it makes a set with `ztcl::pdf create`. It needs `pdftoppm`. |
| `tclsh tools/start.tcl N [-name NAME] [-dir DIR]` | Starts the work on issue N: prints the branches `park/N-*` of origin, each branch `land/*`, `wip/*`, or `wrapup/*` with a commit that names `#N`, and the last 3 comments of the issue. Makes the worktree from the newest branch `park/N-*`, rebased on origin/main, else from origin/main, on the shared Zig cache. |
| `tclsh tools/land.tcl REF [-dry] [-tksuite] [-wrap CMD]` | The only way to main. Rebases a local branch, a commit, or a pushed branch `land/NAME` on origin/main, runs the build, the unit tests, `check-repo`, and the checks of the areas of the changed files, and pushes to main with a fast-forward. It comments on each issue of the commits. `-watch` lands each pushed branch `land/NAME` of origin. `-why FILE` gives the areas and the checks of a file. `-dry` with no REF runs the same checks on the current branch: run it before a push. A failed check of format or of a generated file (repo, cli-doc, bindings, buckets) gets a commit of its fix, and runs again. |
| `tools/cli-doc.sh [ztk]` | Prints the page of the `ztk` program from its help texts. The docs build writes it as `docs/cli.md`, which is not in git. |
| `tests/file-dialog.sh [ztk]` | Runs the file dialog that ztk draws headless in a temp folder: the order and the sort of the list, the hidden files, the completion of a name, the keys, the path bar, the names for a screen reader, and the answers of open, save, folder, and `-multiple`. |
| `tests/svg-import-root.sh [ztk]` | Runs `CANVAS svg import` in `ztk --headless --root DIR` on images of files: a file in the root becomes an item, and `../x.png` and `/x.png` are refused. |
| `tests/help.sh [ztk]` | Checks `--help`, `-h`, and an unknown flag of `ztk` and of `ztk bundle`: the exit code and the first line. It opens no window. |
| `ztk --headless --allow exec,file,channels tests/cli-table.tcl [ztk]` | Runs each subcommand of `ztk` with each flag of `--allow`, `--` and words after the script, names for `doc` and `help`, and a path with a space, and checks the exit code and one line of each. A subcommand of `ztk --help` with no rows fails the check. The check `cli` of the lander runs it. |
| `tclsh tools/crash-decode.tcl ztk.sym < report.txt` | Decodes the ztk frames of a crash report with the symbol file of a release (docs/dev/release.md). `--self-test` checks the tool. |
| `tclsh tools/wiki-code.tcl PAGE.html N` | Prints the code block N of a page of the Tcler's Wiki, for a `wiki:` pin of `tests/apps/pins.txt`. `--self-test` checks the tool. |
| `python3 -I tools/wasm-tk-gen.py` | Reads `src/library/wasm/tk.wit`, the interface of a WebAssembly app, and writes `src/library/wasm/glue.tcl`, `docs/other-languages/window-api.md`, and the binding files of each language into `zig-out/wasm-tk` (docs/other-languages/README.md). It then reads `native.wit`, the native screens of a phone, and writes `native-glue.tcl`, `docs/other-languages/phone-api.md`, and the Rust and Go files. |
| `tests/shell-pty.sh [ztk]` | Starts `ztk --headless` with no script on a pseudo terminal, where the shell of ztcl runs in raw mode, sends `exit`, and checks the status. Use a ReleaseSafe build: its stack protector finds a write past a value. |
| `tests/bundle-headless.sh [ztk]` | Bundles a script into one program file and runs it with `ZTK_HEADLESS=1` and no display. |
| `tests/bundle-ios-plist.sh [ztk]` | Bundles a project for `aarch64-ios` and `aarch64-ios-simulator` with a stub runtime and checks the Info.plist: `UIBackgroundModes` `audio` with `targets {ios {background audio}}`, and none with no background (ztcl#1141). It needs no Mac. |
| `zig build runtimes` | Builds the `ztk` program of each target of `ztk bundle --target` into `zig-out/lib/ztk/runtime/TARGET/`, with the full GUI backend of each platform. `-Druntime-targets=a,b` builds a part of them. |
| `tests/bundle-backends.sh [ztk] [target ...]` | Bundles a script for each target in `zig-out/lib/ztk/runtime` and checks that each program file has the full GUI backend of its platform. |
| `zig build test -Dtarget=x86_64-linux-musl -Dtest-filter=vulkan` | Runs the Vulkan tests in a static program, which opens the Vulkan loader and the driver with `src/sys/elf/loader.zig` (docs/dev/elf-loader.md). `-Dtest-filter=elf` runs the tests of the loader. |
| `tests/static-vulkan.sh` | Runs the same tests with `VK_LOADER_DEBUG=error,warn`. After 600 seconds it prints the stack of each thread with gdb and stops the run. |
| `tests/wayland-smoke.sh` | Runs `ztk` on a private headless compositor. |
| `tests/wayland-gpu.sh [ztk] [render node]` | Runs `ztk` on a private headless sway with the GLES2 renderer, with `ZTK_RENDERER=vulkan` (dma-bufs) and `ZTK_RENDERER=cpu`, and compares a `grim` shot of each. It needs a render node such as `/dev/dri/renderD128`. |
| `tests/wayland-dmabuf.sh [ztk] [modifiers] [render node]` | Runs `ztk` on the small Wayland server of `tests/wayland/icon-server.py` with `zwp_linux_dmabuf_v1` version 4, whose feedback lists only modifiers that are not linear, and checks the format and the modifier of each dma-buf that ztk makes. It needs a render node and a GPU that can make one of the modifiers. |
| `tests/wayland-dmabuf-reject.sh [ztk] [modifiers] [render node]` | Runs `ztk` on the same server with linear last in the list, as mutter lists it, and with imports that fail. It checks that ztk uses the first modifier other than linear, then the next modifier after a failed import, then the CPU renderer when each import fails, with no protocol error. It needs a render node and a GPU that can make two of the modifiers. |
| `tests/dbus.sh` | Runs the D-Bus tests on a private session bus of `dbus-run-session`: the SASL lines, `Hello`, a call, a match, and an error reply. The tests of `src/platform/portal.zig` use a fake bus on a socket pair. |
| `tests/wayland-scale.sh [ztk]` | Runs `ztk` on a private headless sway and weston with an output at scale 2, and checks that a canvas of 200x120 gives a snapshot of 400x240 at the first update, and that `winfo screenwidth` and `screenheight` give the mode of the output divided by the scale. |
| `tests/wayland-input.sh [ztk]` | Sends keys, a resize, the scale 1.5, and the clipboard to `ztk` on a private headless sway, with `wtype` and `wl-copy`. |
| `tests/wayland-toplevels.sh [ztk]` | Opens two toplevels on a private headless sway and checks their titles, the keys of each window after a focus change, the close button, and `destroy`. |
| `tests/wayland-states.sh [ztk]` | Maximizes a window with `wm state . zoomed` on a private headless weston, puts it back with `wm state . normal`, and checks the state and the width. |
| `tests/wayland-csd.sh [ztk] [shots]` | Checks the title bar that ztk draws: on a private headless weston (no xdg-decoration) the content starts below the bar, on sway the content starts at 0, and with `ZTK_WAYLAND_CSD=1` a click of the virtual pointer (`zig build test-pointer`) on the close button runs `WM_DELETE_WINDOW`. With `shots`, it writes `docs/site/shots/linux-csd-*.png` on weston. Set `PYTHON` to a Python with `Pillow` for the shots. |
| `tests/wayland-icon.sh [ztk]` | Runs `wm iconphoto` on the small Wayland server of `tests/wayland/icon-server.py`, which has `xdg-toplevel-icon-v1`, and compares the icon buffers with the photos. |
| `tests/wayland-resize.sh [ztk]` | Runs `ztk` on the small server of `tests/wayland/icon-server.py` with `RESIZE` set, which sends ten configures as a compositor does during a drag of the window edge, and checks that the first commit after the ack of each configure has its window geometry and a buffer of at least its size. |
| `tests/wayland-touch.sh [ztk]` | Runs `ztk` on the same server with `TOUCH=1`, a seat with only `wl_touch`, sends two fingers and a cancel, and compares the touch and pointer events of the script. It checks that ztk releases the `wl_touch` when the seat loses the touch screen. |
| `tests/x11-windows.sh [ztk]` | Opens two toplevels on a private Xvfb and checks their titles, the keys of each window after a focus change, a `WM_DELETE_WINDOW` message, and `destroy`. It needs `xdotool` and `python3`. |
| `tests/x11-scale.sh [ztk]` | Runs `ztk` on a private Xvfb with `Xft.dpi: 192` in the X resources, and checks the size of the X window and the place of a click at the scale 2. It needs `xdotool` and `xprop`. |
| `tests/x11-clipboard.sh [ztk]` | Copies text between two `ztk` on a private Xvfb through the `CLIPBOARD` selection: a short text, and 1,000,000 characters with `INCR`. |
| `tests/x11-icon.sh [ztk]` | Runs `wm iconphoto` on a private Xvfb and compares `_NET_WM_ICON` with the photos. It needs `xprop`. |
| `tests/x11-damage.sh [ztk]` | Changes small parts of a window many times on a private Xvfb, and checks that the X window equals `ztk::snapshot` of the last scene, when each frame sends only its damage. It needs ImageMagick. |
| `ZTK_WAYLAND_DEBUG=1 zig-out/bin/ztk script.tcl` | Prints each Wayland event to stderr: the interface number, the object, and the opcode. |
| `tclsh tools/gen-keysyms.tcl /usr/include/X11/keysymdef.h > src/base/x11keysyms.zig` | Makes the key symbol table of the Wayland backend again. |
| `node tools/web-bench.mjs [--cpu] A.wasm [B.wasm ...]` | Times one frame of the web build in five scenes (hover, scroll, typing, canvas, resize), with the median, the 95th percentile, and the mean. Two files give the ratio of each to the first. |
| `ztk --headless --allow file,channels tools/speed-guard.tcl show\|check\|record [tools/speed-floor.txt]` | Times `ztk::snapshot` of gradients and photos against a flat frame, as ratios (ztk#2457, ztk#2458). `check` fails when a ratio is more than 1.5 times its floor. Use a ReleaseFast build. The lander runs it for a change to the renderer. |
| `tclsh tools/flex-resize.tcl [ztk] [N ...]` | Times 300 resizes of a real X11 window on a private Xvfb with N widgets under `flex` and under `grid` (`bench/flex-resize.tcl`). `zig build bench -- flex` runs the same window headless. |
| `tclsh tools/resize-frame.tcl BACKEND [ztk] [N ...]` | Times 300 resizes of the window of `bench/resize.tcl` with N widgets under `grid` and `pack`, on a private Xvfb (`x11`) or a private headless sway (`wayland-cpu`, `wayland-vulkan`). It prints the time of `update` and each stage of `ZTK_FRAME_STATS`, with the draw of the render thread. `PERF=1` records `perf record -e cycles:u`. |
| `tools/shots.sh [folder]` | Draws the pictures of the docs that the build makes (`tools/pictures.py`, `docs/dev/pictures.md`) into a folder, `zig-out/pictures` by default. |
| `zig-out/bin/ztk --headless --allow exec,file,channels,event,interp tools/samples.tcl OUT [-repeat]` | Draws the samples of `docs/samples/` in each look (Linux, Windows, macOS, a phone), light and dark, and checks that each widget of the reference has a sample (`docs/dev/pictures.md`). |
| `zig-out/bin/ztk --headless --allow interp,exec,file,channels,event,package,clock tools/site-prepare.tcl [OUT]` | Writes the files that the plugin of the site reads into `zig-out/fm`: the pages and pictures of the reference, the samples, the made pictures, the contact sheets, the values of "Why ztk?", the web build and the apps, and the sizes. It checks the pictures with the same pixels. |
| `zig-out/bin/ztk --headless --allow interp,exec,file,channels,event,package,clock tools/site.tcl [-keep] OUT` | Builds the docs site of `docs/site/fm/` with Flight Manual at a pinned commit (`docs/dev/fm-site.md`). Run `zig build wasm` first for the live parts. |
| `zig-out/bin/ztk --headless --allow file,channels,exec tools/site-check.tcl OUT` | Checks the site that `tools/site.tcl` builds: the capabilities of `SECURITY.md`, the links of each `README.md`, and the title, description, `<h1>`, canonical link, and sitemap line of each page. |
| `ztcl --allow file,channels,socket,package,clock,event,exec --tclsh tools/site-live.tcl BASE [PAGE ...]` | Measures the live cells of the contact sheets with the CPU 4 times slower: the time to live and the memory, with one cell and with each cell. |
| `ztcl --allow file,channels,socket,package,clock,event,exec --tclsh tools/site-sheet.tcl BASE [SHOTS]` | Checks the contact sheets of the built site in a headless Chromium at 1280 by 800 and 390 by 844. |
| `zig build libztk` | Builds `zig-out/lib/libtcl9.1.so` and `libtcl9tk9.1.so`, the Tcl and Tk 9.1 of libztk, and `zig-out/include/tk.h` with the Tcl headers of the level. `-Dtcl-api=8.6` builds `libtcl8.6.so` and `libtk8.6.so` for the tkinter of Python 3.13 and older and other programs of Tk 8.6 (docs/python-tkinter.md). |
| `tests/go-sdk.sh [VERSION]` | Runs the first build of a Go app in an empty folder: `go mod init`, `go get` of the binding of this checkout, `go build` with no SDK (it must name the package `ztk`), `cmd/ztk-sdk install` of the SDK of a release (the newest tag by default), `go build`, and a headless run. It changes no setting of go and no cache of the user. It needs `go`, `pkg-config`, and the network to GitHub. |
| `LIBZTK=DIR tclsh tools/tkapi-check.tcl [page.md ...]` | Builds each C example of the pages of the Tk C API (`docs/tkapi/`) with the headers of Tk 8.6, runs it on Tk in a private Xvfb and on the libztk of DIR (`zig build libztk -Dtcl-api=8.6`) headless, and compares the output with the page. `TK9`, `TCL9`, and `LIBZTK9` add the same runs on Tk 9.1. It needs `tk8.6-dev` and `xvfb-run`. |
| `tests/libztk.sh [libdir]` | Runs the Python programs of `tests/libztk/` on libztk with the headless backend and compares their output. |
| `tclsh tools/libztk/bench.tcl LIBDIR\|tk` | Times the startup and a widget-heavy window of tkinter in a private Xvfb, on libztk or on the Tk of the system. |
| `tests/apps/savi/run.sh SRC TCLINC [libdir] [shots]` | Builds the pinned SaVi release against libztk with no change and runs it headless with `tests/apps/savi/shots.tcl`. |
| `zig build wasm` | Builds the browser files into `zig-out/web`: `ztk.wasm`, `ztk.js`, the playground `index.html`, and the examples. |
| `node tests/web-websocket.mjs zig-out/web/ztk.js` | Runs `ztcl::websocket` in the `Interp` of `web/ztk.js` with the grant "web:websocket", on a fake WebSocket that echoes each message: no `web::` with no grant, a text and a binary echo, and an unknown group. It needs `zig build wasm`. |
| `node tests/web-dom.mjs zig-out/web/ztk.js` | Runs the `Interp` of `web/ztk.js` in Node.js with a fake DOM: no command `dom` with no grant, the checks of `DomHost` with the grant "dom", an event of `dom on`, the compute limit, and `ztk::snapshot` (ztk#1404). It needs `zig build wasm`. |
| `node tests/site-live.mjs chromium PROFILE URL [shots]` | Checks the live widgets of the search panel of a site build with the web build (`tools/site.tcl OUT` after `zig build wasm`, URL of the site root) at 1280 and 390 pixels: the panel in `play/ztk.wasm` and no `ztcl-host.wasm`, pictures of `ztk::snapshot` in the strip, the live window of the pane and its keys, "Run it here" in a live window, and no console error. With a folder, it writes `live-ztk-*.png`. |
| `tests/web.sh` | Runs the demo and the gallery in a headless Chromium: DOM input, the accessible roles, WebGPU, WebGL 2, and the CPU renderer in a 2D canvas against the native CPU renderer, a display-p3 canvas, a WebGPU device loss, the CPU time of a frame with WebGPU and with WebGL 2, and the frame time in V8. It needs `node`. |
| `node tests/web-dialogs.mjs chromium PROFILE URL [--shots DIR]` | Opens the playground of a web build (URL of `zig-out/web`) and checks each dialog of ztk on its layer: each type of `tk_messageBox`, `tk_dialog`, and `tk_chooseColor` in a binding and at the top of the script, with Enter, Escape, Tab, Shift-Tab, a click, and a tap. `tests/web.sh` runs it. It exits with 77 in a browser with no JavaScript Promise Integration. |
| `tests/site.sh` | Builds the site with the web build, makes each card of the landing page go live in a headless Chromium, compares its first frame with its poster in light and dark, and sends a click, text, and a toggle. It then checks the size and the aspect ratio of each canvas of the playground and the landing page at three page sizes and the pixel ratios 1, 2, and 3. That check needs `node`. Last, `tests/toy-keys.mjs` checks the keys of the handheld of the Toys page, and `tests/inspect.mjs` checks that the panel of Inspect opens in view and off its widget, its tabs, and the console. `tests/debug-form.mjs` checks the console of the page Debug a form. `tests/touch.mjs` plays the games of the site on two phone sizes in portrait, in landscape, and on the whole screen, with touch emulation and the touch events of the DevTools protocol, and checks the picker of the Toys page and the playground on the same phones. Set `PYTHON` to a Python with `markdown-it-py` and `Pillow`. `SITE_JOBS=N` runs N cases at the same time in one browser (the count of CPUs by default). |
| `tests/usecases.sh [shots]` | Runs the examples of the use-case pages (`examples/usecases/`) in `ztk --headless` and checks their output. With `shots`, it writes the pictures `usecase-*.png` into `docs/site/shots`. |
| `tests/shots.sh` | Checks that two runs of `tools/pictures.py` give the same bytes, and runs each example in `wish`. |
| `tests/docs-live.sh [page]` | Builds the site with the web build and runs each live snippet of the docs pages in a headless Chromium, in light and dark. A snippet with a plain shot must equal its shot, and the first snippet of each page gets edits. It needs `node`. Set `PYTHON` as for `tests/site.sh`. |
| `tests/code-claude.sh [ztk] [shots]` | Runs the window of `ztk code claude` in `ztk --headless` with `/bin/sh` in place of Claude Code, at the isolation levels `interp` and `process`, and checks the terminal, a typed line, a resize, and the panel. It needs a ztcl with the module `ztcl::code::claude`. |
| `ztk --headless --allow interp,file,channels,event,package,clock tests/workshop.tcl` | Tests the core of the Workshop of TclOS (`examples/workshop/`) with a fake model: the parse of an answer, the errors back to the model, the grants, the keep of a version, and the store of a program. |
| `ztk --headless --allow interp,file,channels,event,package,clock,env tests/workshop-ui.tcl` | Tests the window of the Workshop with a fake model: the setup, the grant screen, the run in a frame, the list of programs, the code, and that the key does not show. |
| `ztk --headless --allow interp,file,channels,event,package,clock,env tests/workshop-boot.tcl` | Tests the first boot of the Workshop on 800x480 with the keyboard of the screen: no key, the setup screen, the masked key, the list of models, and the first question of the chat. |
| `tests/workshop-pi.sh [ztk]` | Bundles the Workshop with only the capabilities of the board (clock, event, socket, channels) and a fake `tclos::store`, and runs it headless: the key comes only from the store, each call of the model goes through `ztcl::ai` with it, and a program keeps its files as keys of the store. |
| `tests/skill.sh` | Runs the check script of `skills/ztk-app/SKILL.md` and of `docs/agents.md` in `ztk --headless`. Each must print `n = 1`. |
| `tests/api-index.sh` | Checks that `tools/api-index.tcl` gives the API index for agents as valid JSON. The build of the site writes the index (`tools/site-prepare.tcl`); git has no copy. |
| `node tests/touch.mjs chromium PROFILE URL [--shots DIR]` | Plays each game of a site build (URL of the site root) at 390x844 and 412x915 with touch events: the tap, the touch buttons with one and two fingers, a drag, a long press, a pinch, the keyboard of the screen, a turn of the phone, a sharp canvas, and the button Full screen with the Fullscreen API and with its fallback. It then checks the count of lines of each game of the Toys page, and the sign-in example of the playground in portrait and in landscape: the fit, a tap on an entry, the keyboard of the screen, no zoom at a focus, and a drag. Set `ZTK_TOUCH_ONLY=NAME` for one part (a game, `picker`, or `playground`). |
| `node tests/site-panel.mjs chromium PROFILE URL` | Checks the pane of a command in the search panel of a built site (URL of the site root), in the drop-down of the header field and on the search page: the description, the example, "Run it here" with a run, the options or subcommands, and no error. The docs workflow runs it before the deploy and on the deployed site. |
| `node tests/site-header.mjs chromium\|firefox BROWSER PROFILE URL` | Checks the top bar of a built site at 768 to 1920 px, in Chromium over the DevTools protocol or in Firefox over WebDriver BiDi: one row with the search field 360 to 640 px wide from 1024 px, and the field in a row of its own below. The docs workflow runs it before the deploy. |
| `node tests/site-demos.mjs CHROME PROFILE SITE URL` | Opens each page of a built site with a live demo in a headless Chromium at 1280 by 900, and checks 5 seconds after the load that no `.live-demo` is more than 1,200 px high, or more than 100 px higher than with the scripts off (ztk#1883). Then it checks the bar of the demos of widgets/text and flex at 1280, 1024, 768, 390, and 320 px, in light and dark: one row of 44 px with no control clipped (ztk#1856). |
| `node tests/stage.mjs chromium URL` | Steps through the stage of a build replay (for example `/toys/backspin/` of a site build) with the arrow keys. Each step must pass its check and keep scrollY and the boxes of the stage, and the mark must be on the canvas. It prints the frame times. |
| `tests/observe-mock.sh [shots]` | Runs the mock-up of the observe panel (`examples/observe-mock/`) in `ztk --headless`: each view and state, the flows of `tests/observe-mock.tcl` with `ztk::inject`, and the frame time with `ZTK_FRAME_STATS`. With `shots`, it writes the pictures into `examples/observe-mock/shots` and a contact sheet of each scheme into `zig-out/observe-mock`. |
| `tests/debug-form.sh` | Runs the form of `docs/debug-a-form.md` in `ztk --headless` with its bugs and with its fixes, and checks the answers of `ztk::debug` that the page shows. |
| `tests/debug-examples.sh [shots]` | Runs the examples of the debugging pages (`examples/debug/`, `docs/debug/`) in `ztk --headless`, with their bugs and their fixes, and checks the lines that the pages show. With `shots`, it writes the pictures `debug-*.png` into `docs/site/shots`. |
| `tests/replay.sh` | Runs the script and the check of each step of each replay in `docs/site/replays` in `ztk --headless`. Each check must give 1. |
| `ztk --headless --exit-after-frames 1 tools/api-parity.tcl report` (with `--allow file,channels,exec,webview`) | Prints the coverage of ztk in the Zig, Go, and Rust bindings: each widget, its options, and the commands of Tk and `ztk::`. `check` fails when a count of gaps, or the count of `ztk::` commands that are a Tcl proc, is larger than in `tools/api-parity.txt`; write the smaller counts in that file when they fall. A line `<!-- tabs for: Go, Rust -->` before a tab group of a topic of only some languages names the languages that it needs. |
| `zig-out/bin/ztk --headless --allow file,channels,exec,env,webview tools/doc-snippets.tcl [-strict] [PAGE ...]` | Builds the Zig, Go, and Rust blocks of each tab group of the docs, runs each one with the headless backend, and compares its picture with the picture of the Tcl block of its group. A line `<!-- check: skip -->` after a tab line skips the block, `<!-- check: build -->` only builds it, and `<!-- check-setup: CODE -->` runs CODE before it. It needs `zig build libztk`. |
| `ztk --headless --allow file,channels,exec,env tools/setget-langs.tcl SITE [-strict] [COMMAND ...]` | Runs the blocks "Set and get" of the widget pages (ztk#1868) in C, Zig, Go, and Rust on libztk, from `assets/ztk-lang.tcl` of a site build, and compares the value of each getter with `cget` of Tcl at the level of libztk. It needs `zig build libztk`, and `TCL_INCLUDE` for the C programs. The Zig programs build with `zig build doc-snippets`. |
| `ztk --headless --allow file,channels,exec tools/check-commands.tcl [ztk]` | Checks the command reference of `docs/commands/`: a page for each registered command, the same headings on each page, a link from the index, and with a ztk program, each example in `ztk --headless`. A new command gets a page and a line in `docs/site/fm/pages.fm`. |
| `ztk --headless --allow file,channels,exec tests/pdfview-examples.tcl [ztk]` | Runs each example of `ztk::pdfview` headless: the blocks of `docs/widgets/pdfview.md` and `docs/commands/pdfview.md`, the viewer `examples/pdfview.tcl` with its buttons, its page field, and its keys, and the gallery. |
| `tests/dnd-docs.sh [ztk]` | Runs the examples of `docs/drag-and-drop.md` in `ztk --headless` and checks the drops, the highlight of a target, and the drags between widgets with `ztk::inject`. |
| `tests/dnd-web.sh` | Runs `tests/dnd-web.mjs` on the playground example `dnd` in a headless Chromium: an in-app drag by mouse and by touch, and drops of text and of a file from outside the page with `Input.dispatchDragEvent`. It needs `node` and `zig build wasm`. |
| `tests/cursor-web.sh` | Runs `tests/cursor-web.mjs` on the playground in a headless Chromium: the CSS cursor of the canvas over a button, a disabled button, an entry, a label, and a sash, with `ztk::style cursors web` and `tk`. |
| `tests/web-files.sh` | Runs `tests/web-files.mjs` on a page of the web build in a headless Chromium: the capability `file`, the save and the load of `/appdata`, a save to `/documents` in the file box that the open box lists after a load of the page again, the device buttons with the file picker, a download, and a save dialog, and the picker of a folder. It needs `node` and `zig build wasm`. |
| `tests/web-windows.sh [ztcl]` | Runs `tests/web-windows.tcl` with `ztcl::browser` on `tests/web-windows.html`: an app in a small frame with `overflow: hidden`, with a `tk_chooseColor` dialog, a menu at the bottom edge, and the list of a combobox at the right edge. Each one must draw past the frame on its layer and take a click. The argument or `ZTCL_BROWSER` gives a ztcl with `ztcl::browser`; with none, it exits with 77. It needs `zig build wasm`. |
| `tests/android-webview.sh [-s SERIAL] [ztk] [target]` | Bundles `tests/webview/contract.tcl` with the grant `webview` into an APK, runs it on the running Android emulator or device, and prints the result of each check of the contract of `ztk::webview` on the engine of `android.webkit.WebView`. It needs the runtime of the target and `adb`, as `tests/android-native.sh` does. |
| `tests/web-webview.sh` | Runs `tests/web-webview.mjs` on `tests/web-webview.html` in a headless Chromium: the iframe of `ztk::webview` in the web build at the content box of the widget, the load and title events, a click that runs `ztk.call` and `ztk.emit`, `eval -command`, and the hide of the iframe with `pack forget` and `destroy`. It needs `node` and `zig build wasm`. |
| `tests/web-pixels.sh` | Runs `tests/web-pixels.mjs` on the vector example of the playground in a headless Chromium with WebGL 2 and the CPU renderer: at the device pixel ratios 1, 1.25, 1.5, and 2, with a page that fits the window and a page smaller than it, the canvas has no CSS transform and a screenshot of the canvas equals its backing store (ztk#2349). It needs `node` and `zig build wasm`. |
| `tests/polyglot.sh [shots]` | Builds `examples/polyglot` (a Go main program, a Rust static library, and a Tcl window in one interpreter) on the libztk of `zig-out/lib` with cargo and go, runs the tests of the Rust library, and runs the program headless: each language must put its line in the window. With `shots`, it writes `docs/site/shots/polyglot-*.png`. It needs `zig build bindings` and `zig build libztk`. |
| `tests/web-layer.sh` | Runs `tests/web-layer.mjs` on `tests/web-layer.html` in a headless Chromium: a ztk layer with the option `transparent` of `mount` over a page, with WebGPU, WebGL 2, and the CPU renderer. The canvas must be clear where the app draws nothing and opaque where it draws, and a click must reach a link under the layer. It needs `node` and `zig build wasm`. |
| `tests/web-threads.sh` | Runs `tests/web-threads.mjs` on `tests/web-threads.html` in a headless Chromium: the threads of an app with the grant "thread", each one a Web Worker (ztk#2262). It checks the replies, a script of a thread in the main interpreter, `vwait`, a pool, the errors of the commands that wait, an app with no grant, and an app of `ztk bundle --target wasm --allow thread`. It needs `node`, `zig build`, and `zig build wasm`. |
| `tests/toys.sh [ztk]` | Runs each game of `docs/toys/` in `ztk --headless`, with its native host `docs/toys/native/toyhost.tcl`, or on `ztk::game` with no host (Skate Pond): the zoom with no touch buttons, a key into `toy_input`, each touch gesture of each game, the bot of the endless run, each shipped level of the generators with its solver or bot, and the main script of the app of each game. |
| `tests/game.sh [ztk] [shots]` | Runs the game of `docs/game-loop.md` twice in `ztk --headless`: a jump from a key, a save that the second run loads, and the same place of the ball after the same steps. With `shots`, it writes the pictures `widget-game-*.png` of the two live windows of the page into `docs/site/shots`. |
| `ztk --headless --allow file tools/keyboard-emoji-shots.tcl [OUTDIR]` | Writes the pictures of the emoji picker of the on-screen keyboard (`docs/commands/keyboard.md`) into `docs/site/shots`, or OUTDIR. |
| `ztk --headless tools/toys-curate.tcl GAME` | Makes the list of the shipped levels of a game of `docs/toys/` from its generator, and prints an estimate of the time of play. Use a ReleaseFast build. |
| `ZTK_TEST_WINDOWS=1 zig build test -Dtest-filter=windows` | On Windows: runs the tests of the Win32 backend with hidden windows. Without the variable they are skipped. |
| `ZTK_RENDERER=cpu\|d3d12\|warp zig-out/bin/ztk script.tcl` | On Windows: runs a script in a window with the CPU output, Direct3D 12, or Direct3D 12 on WARP. The default is Direct3D 12, and the CPU output when no device exists. |

Each later task adds its commands to this table.

## Rules

1. Do one task at a time, in the order of the task index. Do what the task file says and stop at its "Out of scope" list.
2. Run `zig build test` before each commit. The tests must pass.
3. Add no dependency that section 6 of the plan does not list. ztk needs only the interfaces of the platform, ztcl, and the Zig standard library. The one exception is the decoders of JPEG and WebP, libjpeg-turbo and libwebp, compiled from their pinned source and linked statically (`docs/references/dependencies.md`). The build option `-Dheif`, off by default, adds libheif and libde265 for HEIC: the owner allowed them on 2026-11-29 as an opt-in. The core, the text code, the headless backend, and the direct backend link no other library.
4. Copy no code from Tk, and no code from a project with a GPL, LGPL, or AGPL license. The one exception is libheif and libde265 (LGPL-3.0), which the owner allowed on 2026-11-29 only as the opt-in `-Dheif`: link them only behind that option, and copy none of their code into ztk. zslice and Printdeck have the AGPL: do not open their source for a ztk task. Follow the manual pages of Tk and the behavior of `wish` 8.6.16. Credit each source in `docs/references/`.
5. The ztk library turns on no capability of ztcl and reaches the host only through its backend. Only the `ztk` program turns on a capability, from a flag.
6. ztk keeps its state in its own allocator. It keeps no value of the ztcl arena after a command returns.
7. Each number in a doc is measured. Give the command, the date, and the machine. A test that did not run is skipped or blocked. It is not a pass.
8. Do not change a golden file to make a test pass.
9. Start each source file with a `//!` comment that explains its algorithm, and an SPDX line for BSD-2-Clause.
10. Do not name an AI model or an AI vendor in a file or in a commit message.
11. Keep local paths and private data out of the repository.
12. Stop only your own processes, by PID. Do not open a window on the live desktop session, and do not create a display surface with the direct backend on the development machine, unless a task says so.
13. Do not change the ztcl repository. A request to ztcl goes in the report of your task.

## Token use

Use as few tokens as the work permits. These rules apply to your thoughts, to the messages between agents and sessions, and to the tool calls. They do not apply to the text that a person reads: commits, PRs, issues, docs, and the report to the user follow WRITING.md.

Thoughts and messages between agents:

- Write in short form: symbols, issue numbers, paths, and key words. Write no full sentences, no greeting, and no summary of what the reader knows.
- State a decision one time. Do not list the options that you do not use.
- A message to an agent has the goal, the scope, the rules that differ from this file, and the form of the report. Point to a file or an issue. Do not copy its text.
- An agent reports one line for each item: the issue, the commit, the state. It reports at the end, or when it cannot continue.

Tool calls:

- Put the commands that do not depend on each other in one call.
- Limit each output: `grep -n` with a pattern, `sed -n A,Bp`, `head`, `tail`, `--json` with `-q`. Do not print a full file or a full log.
- Read only the part of a file that the change needs. Do not read a file again after an edit.
- Send a long build, test, or suite to the background with its output in a log file. Read only the last lines of the log.
- Edit with one script for each change. Build and test in the same call.
- Use one worktree for each branch, so that tests of one branch run while you edit the next branch.

`ztcl code` (the module `ztcl::code`, `docs/modules/code.md` of ztcl) has tools with short output. Build the runner in the ztcl tree with `zig build`, and use its `zig-out/bin/ztcl code` in place of `grep`, `cat`, `sed`, and a direct run of a long command:

- Search and read: `ztcl code 'grep TEXT src -glob *.zig'`, `ztcl code def NAME`, `ztcl code outline FILE`, `ztcl code show FILE NAME` (the lines of one definition) or `ztcl code show FILE A-B`.
- Edit: `ztcl code replace FILE OLD NEW`, `ztcl code edit FILE {OLD NEW OLD NEW}`, `ztcl code lines FILE A B TEXT`. Each change prints one line.
- Run: `ztcl code run zig build test` gives the error lines and the tail, and keeps the full output in `.git/ztcl-code/run-N.log`. `ztcl code 'run -ask "QUESTION" {COMMAND}'` gives the answer of a cheaper model about the output.
- Put several commands in one script: `ztcl code 'def NAME` + newline + `show FILE NAME'`.

`ztcl code` has `exec`. Use it only on your own tree.

`.mcp.json` gives an agent the tools of `ztcl debug --mcp` (`docs/debugging.md` of ztcl): `ztcl_run`, `ztcl_explain`, `ztcl_records`, `ztcl_eval`, and `ztcl_disasm`. It needs `ztcl` 1.0.0-beta.2 or later on the PATH, for example from the Homebrew tap.

Work:

- Reproduce a bug with the smallest script before you read the code.
- For a difference from Tcl or Tk, generate many inputs, run them in the reference program (tclsh or wish) and in ztk, and diff the outputs. Fix until the diff is empty.
- Do not start an agent for work of a few tool calls. Start an agent for a set of issues that does not depend on your work.
- Tell the user only the result, the open decisions, and the failures.

## Generated files

A file that a tool makes is not in git. `zig build libztk` makes the C ABI of the bindings in the cache with api-gen. `zig build bindings` writes the Go, Rust, and C files of `bindings/` and `bindings/langs.json`. The docs build (`tools/site.tcl`) makes `docs/cli.md` and `bindings/langs.json`. The tag of a release has the files of the bindings (`tools/release-tag.tcl`). Do not commit these files, and do not add a check that compares a file with the output of its tool. The files that stay in git are in [docs/dev/generated.md](docs/dev/generated.md), with the reason for each.

## Commits and lands

- Follow the commit rules in WRITING.md.
- Add no attribution lines, co-author lines, or session links.
- Do not push, add a remote, or make a tag, unless the user asks. A branch `land/NAME` and the lander are the exceptions: they are the way to main.
- Start each issue with `tclsh tools/start.tcl N`. Continue parked work, never redo it. Park unfinished work as `park/<N>-<name>` with a note on the issue.
- Open no pull request. Work on a branch in a worktree, with no merge commit.
- Name the issue in each commit: `#N` for a part of the work, `Closes #N` for the last part.
- Write the changelog entry of a change as a new file in `changes/` ([changes/README.md](changes/README.md)), not in `CHANGELOG.md`.
- Run `tclsh tools/land.tcl -dry` on the branch first: it runs the checks of the lander on the current branch, and pushes and comments nothing. Then land with `tclsh tools/land.tcl BRANCH` on a host with a build, or push the branch as `land/NAME`: the lander of the host (`tclsh tools/land.tcl -watch`) lands it. The lander rebases the branch on main, runs the checks of its areas, and pushes to main only when they pass (the top of `tools/land.tcl` has the steps and the areas). It comments on each issue with the commit and the milestone, and closes the issues of `Closes #N`. A failed land comments on the issue with the failed checks and keeps the branch.
- Use the shared Zig cache of the repo in each worktree: `~/Projects/.cache/ztk-zig` (`zig build --cache-dir ~/Projects/.cache/ztk-zig`). Do not delete it. The lander prunes it at 30 GB.
- CI does not run on a push. The release agent starts a full run of main each hour. It fixes a small failure, and writes a ticket for each other failure.
