# tools: the scripts for the work on ztk

These programs do the work around the code: land a change, compare ztk with the real Tk, build the docs site, take pictures, and make a release. None of them is a part of the `ztk` program that people download. `zig build` runs the generators in `api-gen/`, `emoji-gen/`, and `prim-gen/`. A person runs the others by hand, or the lander and CI run them.

Most tools are Tcl scripts, so they also show ztk in use. The comment at the top of each file has its exact command and its options.

## How to run one

There are two forms, and the top of each file says which one it uses:

```sh
tclsh tools/start.tcl 2506
zig-out/bin/ztk --headless --allow file,channels,exec tools/check-commands.tcl zig-out/bin/ztk
```

The first form runs in any Tcl. The second form needs the ztk that you built. A script in ztk has only the capabilities that `--allow` lists. When a tool fails with an unknown command such as `exec`, compare your list with the one at the top of its file.

## The path of a change

1. `tclsh tools/start.tcl N` makes a worktree for issue N. When a branch has earlier work on N, it continues that work.
2. You change the code and commit.
3. `tclsh tools/land.tcl -dry` finds the areas of the changed files and runs the checks of those areas. The tables `areas` and `checks` in `land.tcl` have the rules.
4. `tclsh tools/land.tcl BRANCH` does the same on the newest main, then pushes to main. This is the only way to main.

## Every loose file

### Land and check

| File | What it does |
|---|---|
| `start.tcl`, `land.tcl` | Start the work on an issue, and check and land it. |
| `test.tcl` | Runs the unit tests of one area, or of the changed files. |
| `check-repo.tcl` | Fails on a local path or a banned name in the repository, and on a unit test with no area. |
| `check-shared.tcl`, `shared.sha256` | Check the files that ztk shares with ztcl. |
| `copyright.tcl` | Finds a source header without its copyright line. |
| `ci-paths.tcl` | Selects the jobs of CI from the changed files. |
| `package-paths.tcl`, `ztcl-package.tcl` | Check that ztk, and the ztcl that it uses, build as fetched packages. |
| `modmap.zig`, `modmap.areas` | Print the map of the modules of `src/`, and the areas and layers that it checks. |
| `speed-guard.tcl`, `speed-floor.txt` | Fail when the CPU renderer gets slower than its stored ratios. The workflow Main check runs it after each land. |
| `wasm-size.tcl`, `wasm-size.txt` | Fail when the web build is over its size budget. |
| `theme-contrast.tcl` | Checks the contrast of the colors of each theme. |
| `vouch.tcl` | Reads the list of trusted people. |
| `zig-capped.tcl` | Runs a command under the memory cap of AGENTS.md. |

### Compare with the real Tk

| File | What it does |
|---|---|
| `fetch-tk.tcl`, `build-tk9.sh` | Download the source of Tk, and build Tcl and Tk 9.1 as a reference. |
| `oracle.tcl` | Runs one script in `wish` and in ztk and prints the difference. |
| `oracle-pack.tcl`, `oracle-grid.tcl`, `oracle-place.tcl`, `oracle-colors.tcl` | Scripts for `oracle.tcl`: random layouts, and the color names. |
| `tksuite.tcl`, `tktest.tcl`, `tksuite-bg.zig` | Run the test files of Tk on ztk. `tktest.tcl` stands in for `tcltest`, and `tksuite-bg.zig` is the second app of a run on Windows. |
| `tksuite-bucket.tcl`, `tksuite-buckets.tsv`, `tksuite-areas.tsv` | Give each open test of the suite a reason and an area. |
| `tksuite-record.tcl` | Writes the nightly record of the suite. |
| `tksuite-wish*.tsv` | The results of the real `wish`. The names have the Tk release (`91`) and the system (`aqua`, `win`). |
| `tk-run.tcl` | Runs the test files of Tk on a real `wish`. |
| `damaged.zig` | Reads damaged pictures and fonts, with one process for each file. |
| `tk-fuzz.tcl` | Calls each command with fixed and random arguments in ztk and in `wish`. |
| `tk-count.tcl`, `tk-introspect.tcl` | Count the size of Tk, from its source and from a running `wish`. |
| `tkapi-check.tcl` | Builds the C examples of the Tk C API pages and runs them on Tk and on libztk. |
| `font-oracle.tcl` | Prints the facts of a font that the unit tests compare with. |
| `fetch-apps.tcl`, `wiki-code.tcl` | Download the pinned Tk apps of `tests/apps/pins.txt`, and print one code block of a page of the Tcler's Wiki. |
| `pdf-pixels.tcl` | Compares PDF pages of ztk with `pdftoppm`. |

### The docs site and its checks

| File | What it does |
|---|---|
| `site.tcl`, `site-prepare.tcl` | Build the site, and write the files that it reads first. |
| `site-check.tcl`, `site-a11y.tcl`, `site-sheet.tcl`, `site-live.tcl` | Check the links and heads of the pages, the accessibility, and the contact sheets, and measure the live cells. |
| `site-webp.tcl` | Adds a WebP beside each PNG of a built site. |
| `serve.tcl` | Serves a folder on 127.0.0.1 for the browser tests. |
| `cli-doc.sh` | Prints the page of the `ztk` program from its help texts. |
| `refdoc.tcl`, `ref-check.sh`, `ref-coverage.tcl`, `ref-looks.tcl` | Read the entries of the reference (`docs/reference/`), check them, find missing options of a widget, and draw the pictures. |
| `check-commands.tcl` | Checks that each command has a page and that its examples run. |
| `api-index.tcl` | Writes the API index for agents as JSON. |
| `doc-style.py` | Checks the form of commands and tables in the docs. |
| `doc-snippets.tcl`, `widget-langs.tcl`, `setget-langs.tcl` | Build and run the examples in other languages. |
| `api-parity.tcl`, `api-parity.txt` | Count what the bindings lack, and keep the allowed count. |
| `changelog.tcl` | Collects the entries of `changes/`. |

### Pictures

| File | What it does |
|---|---|
| `pictures.py`, `shots.sh` | Make each picture that a headless run can draw. |
| `game-shots.tcl` | Helpers of `pictures.py` for the game pages. |
| `samples.tcl`, `sheets.tcl` | Draw the widget samples in each look, and the contact sheets. |
| `hero.py`, `desk-shots.tcl`, `showcase-shots.tcl`, `gallery-shots.tcl` | Make the pictures of the README, the home page, and the platform pages. |
| `keyboard-shots.tcl`, `keyboard-lang-shots.tcl`, `keyboard-emoji-shots.tcl`, `keyboard-feedback-shots.tcl` | Take the pictures of the on-screen keyboard. |
| `magnifier-shots.tcl`, `titlebar-shots.tcl` | Take the pictures of the magnifier and of the macOS title bar. |
| `rtl-audit.tcl` | Draws each widget with text from right to left. |

### Releases

| File | What it does |
|---|---|
| `release-tag.tcl`, `release-build.tcl`, `release-runtimes.tcl` | Tag a release, build its archives, and build its runtimes. |
| `release-sign.tcl`, `release-publish.tcl`, `release-draft.tcl`, `runtime-sign.zig`, `release-verify.zig` | Sign the draft of a release, and check the signature and publish it. |
| `runtimes-check.tcl` | Installs the runtimes of a dry run as a user does. |
| `libztk-kit.tcl`, `kitpaths.tcl` | Build the SDK of a target, and check the paths in its macOS libraries. |
| `pe-imports.tcl` | Checks the DLLs that a Windows program loads at its start. |
| `crash-decode.tcl` | Gives the function names of a crash report. |
| `stacks.tcl` | Tests ztk on Linux distributions in virtual machines. |

### Speed, generators, and the rest

| File | What it does |
|---|---|
| `flex-resize.tcl`, `resize-frame.tcl` | Time the resize of a real window. |
| `web-bench.mjs` | Times a frame of the web build in Node.js. |
| `gen-keysyms.tcl`, `unihan-pinyin.tcl`, `cef-capi.tcl` | Write a source table from the files of X11, Unicode, and the Chromium engine. |
| `wasm-tk-gen.py` | Writes the glue and the pages of the interface for WebAssembly apps. |
| `pi-app.tcl` | Packs an app folder for the Raspberry Pi image. |
| `toys-curate.tcl` | Selects the levels of a game of the Toys page. |

## The folders

| Folder | What it has |
|---|---|
| `api-gen/` | Writes the C, Go, and Rust bindings ([README](api-gen/README.md)). |
| `emoji-gen/`, `prim-gen/` | Programs that `zig build` runs: the emoji table of the keyboard, and the drawing primitives of the CPU renderer. |
| `guide/` | The Ember style guide ([README](guide/README.md)). |
| `libztk/` | The Python wheel, a build of `_tkinter`, and a benchmark of tkinter. |
| `macos/`, `windows/` | Helpers for real windows: the accessibility tree, a drag of a corner, and window pictures. |
| `native-ref/` | Draws the controls of AppKit, the reference for the macOS look. |
| `tools/claude/` | The hook that checks the shell commands of a coding agent. |

## What to watch out for

- **Some files are copies.** `shared.sha256` lists the files that ztcl has too. A change here alone fails `check-shared.tcl`.
- **Do not edit the record of the Tk suite.** Only the nightly run changes it, with `tksuite-record.tcl`.
- **`tk-fuzz.tcl -accept` and `speed-guard.tcl record` write the expected results.** Read the difference before you use them.

## Read more

- [AGENTS.md](../AGENTS.md) and [the page of the commands](../docs/dev/commands.md): the full command lines.
- [Generated files](../docs/dev/generated.md), [the pictures of the docs](../docs/dev/pictures.md), [the site build](../docs/dev/fm-site.md), and [the release process](../docs/dev/release.md).
