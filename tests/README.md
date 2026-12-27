# tests: ztk from the outside

These scripts test the finished `ztk` program, as a person or another program uses it. They start it in a real place: a private Wayland or X11 server, a headless browser, a phone emulator, or the headless backend. The unit tests, which run inside one Zig program, are in [src/tests/](../src/tests/README.md).

Most tests are one shell script at the top of this folder. The folders have the apps, the data, and the expected results that the scripts use.

## How one test works

`tests/x11-input.sh` is a good first one to read:

1. It looks for its tools, `Xvfb` and `xdotool`. When one is missing it prints `SKIP:` and exits with 77.
2. It starts a private X server on a free display number, so no window opens on your desktop.
3. It starts `ztk` with `tests/scripts/input.tcl`, a small app that prints a line for each change.
4. It sends keys, a click, and a resize, and compares the printed lines and the pixels of a screenshot.
5. It stops the processes that it started and exits with 0 or 1.

A test of the browser has two files: `web-damage.sh` starts the server and the browser, and `web-damage.mjs` drives the page. Run the `.sh` file.

## Which script

The first word of the name is the subject.

| Name | What it tests | What it needs |
|---|---|---|
| `wayland-*`, `x11-*`, `tray-linux`, `systray-x11`, `dbus` | The Linux backends: input, scale, clipboard, icons, resize | Linux, with sway or weston, or Xvfb |
| `macos-*` | Accessibility and live resize of a macOS window | A Mac |
| `window-shot.tcl`, `emoji-window` | One real window on the desktop | A display |
| `ios-*` | An app in the iOS Simulator | A Mac with Xcode |
| `android-*` | An app on an emulator or a device | `adb`, and most need the Android runtime |
| `web`, `web-*`, `cursor-web`, `dnd-web` | The web build | `node`, `zig build wasm`, and often Chromium |
| `site`, `site-*`, `docs-live`, `pages`, `theme`, `stage`, `touch` | The built docs site | A site build and Chromium |
| `bundle-*`, `pi-*`, `runtime-download`, `get-download` | `ztk bundle` and the downloads | `zig build` |
| `libztk`, `ztk-tkinter`, `go-sdk`, `sdk-user-path`, `polyglot` | The libraries for C, Python, Go, and Rust | `zig build libztk` or a release |
| `cli`, `cli-table`, `help`, `shell*` | The command line and the shell | `zig build` |
| `canvas-diff`, `canvas-pixels`, `demo`, `tk-fuzz.tsv` | The same result as the real Tk. `tk-fuzz.tsv` is the record of `tools/tk-fuzz.tcl`. | Some need `wish` |
| `apps`, `famous-apps`, `usecases`, `toys`, `game`, `workshop*`, `debug-*`, `dnd-docs`, `replay`, `skill` | The examples and the code of the docs | `zig build` |
| `webview*` | `ztk::webview` with the engine of the system, or with Chromium | The engine |
| `release-*`, `kitpaths`, `land-fails` | The release and the lander | See the top of the file |

The comment at the top of each script has its use, its arguments, and its tools. [The page of the commands](../docs/dev/commands.md) has a longer line for many of them.

## The folders

| Folder | What it has |
|---|---|
| `android/`, `ios/`, `macos/` | The small apps that the scripts of each platform install and drive. |
| `apps/` | Existing Tcl/Tk apps, such as tkcon and gitk. `pins.txt` names the releases that `tools/fetch-apps.tcl` downloads, and one script for each app drives it. |
| `canvas/` | Probes of the canvas, `NAME.tcl`, with the answers of the real Tk in `NAME.out`. |
| `canvas-pixels/` | The scene that ztk and `wish` 9.1 both draw. |
| `code-claude/` | The check of the window of `ztk code claude`. |
| `elf/` | A C library for the test of the ELF loader of a static program. |
| `fixtures/` | A stylesheet for the unit test of `ztk::style load`. |
| `golden/` | The stored pictures and scenes of the unit tests. |
| `libztk/` | C and Python programs, and the output that each must give in a `.want` file. |
| `oracle/` | The smallest script of an open difference between `grid` of ztk and of Tk. |
| `pi/` | Apps for the image of the Raspberry Pi. |
| `scripts/` | Small apps that the Linux tests and `demo.sh`, `apps.sh`, and `frame-fix.sh` run. |
| `stacks/` | The list of Linux distributions and compositors that `tools/stacks.tcl` starts in virtual machines. |
| `top/` | A recorded run for the test of the observe panel. |
| `wasm/` | WebAssembly modules that run as apps ([README](wasm/README.md)). |
| `wayland/` | A small Wayland server in Python, for cases that sway and weston do not give, and a virtual pointer. |
| `webcheck/` | An app that the web check must report. |
| `websnapshot/` | The app and the page of the test of `ztk::snapshot` in a browser. |
| `webview/` | The contract of `ztk::webview`, which each engine must pass, and tests of the Chromium engine. |
| `webzip/` | A correct app for `ztk bundle --target web`. |
| `x11/` | A helper that sends the close message of a window. |

## What to watch out for

- **77 is a skip.** Do not count it as a pass. Read the line `SKIP:` to see what is missing.
- **Build first.** Most scripts use `zig-out/bin/ztk`, or the program that you give as the first argument. An old build gives old results.
- **Do not change `golden/`, `.out`, or `.want` files to make a test pass.** They are the expected result.
- **Keep new tests private.** A test starts its own display server and stops only its own processes. It opens no window on the desktop.

## Run one

```sh
zig build
tests/cli.sh
tests/x11-input.sh
```

`tclsh tools/land.tcl -why FILE` prints the checks that a change of FILE runs before it goes to main.
