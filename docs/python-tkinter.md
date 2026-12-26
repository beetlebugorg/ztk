# Python tkinter on ztk

Python's `tkinter` is a small C module, `_tkinter`, over the libraries libtcl8.6 and libtk8.6. libztk is one shared library with ztcl and ztk that has the C API of Tcl 8.6 and the part of the C API of Tk 8.6 that `_tkinter` and common extensions call. A tkinter program runs on ztk with no change to the program and no change to Python.

`zig build libztk` builds Tcl and Tk 9.1 by default (ztk#2368). The `_tkinter` of Python 3.13 and older links Tcl and Tk 8.6, so build libztk for it with `-Dtcl-api=8.6`, as the steps below do. Python 3.14 and later can link Tk 9; the [level of Tcl and Tk](#the-level-of-tcl-and-tk) gives the names of each build.

> [!WARNING]
> libztk is new. It runs on Linux, macOS, and Windows. The table below gives the programs that were checked and the gaps that are known.

## Build and run

```sh
zig build libztk -Dtcl-api=8.6
LD_LIBRARY_PATH=zig-out/lib python3 your_app.py
```

On macOS the step writes `libtcl8.6.dylib` and `libtk8.6.dylib`. The `_tkinter` of Homebrew links Tk 9, and the `_tkinter` of the system links Tk 8.5, so build a `_tkinter` for libztk once, and put its folder on the path of Python:

```sh
zig build libztk -Dtcl-api=8.6
TCL_INCLUDE=zig-out/include tools/libztk/build-tkinter.sh python3
PYTHONPATH=zig-out/tkinter python3 your_app.py
```

`tools/libztk/build-tkinter.sh` fetches `_tkinter.c` and its files from CPython at the tag of the version of `python3`, and builds them against libztk with an rpath to `zig-out/lib`. It needs the Tcl headers of the level, which `zig build libztk` installs in `zig-out/include`.

With `-Dtcl-api=8.6` the step writes two files. `zig-out/lib/libtcl8.6.so` has ztcl and ztk, the Tcl functions, and the Tk functions with the prefix `ztk_`. `zig-out/lib/libtk8.6.so` is small: it links libtcl8.6.so and has the names of the Tk functions, each a jump to its `ztk_` function. So `_tkinter` gets one copy of ztcl, and a C program built against libztk records both libraries, as with Tcl and Tk, and also runs on the libraries of Tcl and Tk.

On Windows the step with `-Dtcl-api=8.6` writes `zig-out/bin/tcl86t.dll` and `zig-out/bin/tk86t.dll`, the names of a Tcl and Tk 8.6 with threads, and their import libraries `tcl86t.lib` and `tk86t.lib` in `zig-out/lib`. `tk86t.dll` imports `tcl86t.dll` by name, and it also has `Tk_GetHINSTANCE`, the module handle of `tk86t.dll`, which `_tkinter` gives to `GetModuleFileNameW`. Put both DLLs in the folder of the program, or in a folder of `PATH`:

```sh
zig build libztk -Dtcl-api=8.6
zig cc -o app.exe app.c zig-out/lib/tcl86t.lib zig-out/lib/tk86t.lib
cp zig-out/bin/tcl86t.dll zig-out/bin/tk86t.dll .
```

The `_tkinter` of python.org links the Tcl and Tk DLLs of its own folder by name. The wheel ztk-tkinter (below) loads ours first, so tkinter runs on libztk with no change to the install.

The step also installs `zig-out/include/tk.h`, a header with the part of the Tk API that libztk has, written from the manual pages of Tk, and the Tcl headers of the level from the package of ztcl (9.1 or 8.6; 9.0 uses those of 9.1). Use them to build a C program such as SaVi.

### The level of Tcl and Tk

`zig build libztk -Dtcl-api=8.6` or `-Dtcl-api=9.0` builds the libraries of that level in place of 9.1, the default (ztk#883, ztk#2368), with the ztcl of the same `-Dtcl-api`:

| | 8.6 | 9.0 | 9.1 (default) |
|---|---|---|---|
| Linux | `libtcl8.6.so`, `libtk8.6.so` | `libtcl9.0.so`, `libtcl9tk9.0.so` | `libtcl9.1.so`, `libtcl9tk9.1.so` |
| macOS | `libtcl8.6.dylib`, `libtk8.6.dylib` | `libtcl9.0.dylib`, `libtcl9tk9.0.dylib` | `libtcl9.1.dylib`, `libtcl9tk9.1.dylib` |
| Windows | `tcl86t.dll`, `tk86t.dll` | `tcl90.dll`, `tcl9tk90.dll` | `tcl91.dll`, `tcl9tk91.dll` |
| `$tk_version`, `$tk_patchLevel` | `8.6`, `8.6.16` | `9.0`, `9.0.4` | `9.1`, `9.1.0` |

The Tk library records the Tcl library of its level: the SONAME on Linux, the install name on macOS, and the import name on Windows. An interp of `Tcl_CreateInterp` follows the Tcl release of the level, and `package provide Tk` gives the patch level of Tk. `zig-out/include/tk.h` has the version macros of the level. `tests/libztk.sh` runs `tests/libztk/version.c` on each level in its folder.

No Linux Python links Tcl/Tk 9, so `tools/libztk/tkinter9.sh` tests tkinter on the 9.0 and 9.1 libraries (ztk#884):

```sh
tools/libztk/tkinter9.sh 9.1            # builds libztk -Dtcl-api=9.1 in a temporary folder
tools/libztk/tkinter9.sh 9.0 PREFIX     # uses the build of zig build libztk -Dtcl-api=9.0 -p PREFIX
```

It downloads `_tkinter.c` and its files at the tag of the local `python3`, and the Tcl 9 headers of the level. It builds `_tkinter` two times: with no macro, as a Linux distribution does, and with `WITH_APPINIT` and `TCL_WITH_EXTERNAL_TOMMATH`, as Homebrew does. Each build must import only names that the libraries export (`nm -u`), and must pass `hello.py`, `photo.py`, and `version9.py` of `tests/libztk` with `ZTK_HEADLESS=1`. It needs `cc`, `curl`, the network, and the internal headers of Python (`include/python3.X/internal`). A `python3` with no `tkinter` package gets the package of the same tag.

The backend comes from the environment:

| Variable | Backend |
|---|---|
| `ZTK_HEADLESS=1` | The headless backend, with the clock of the process. No window opens. |
| `ZTK_SCALE=S` | With `ZTK_HEADLESS=1`: the scale of the window, from 0.25 to 16, as the flag `--scale` of `ztk` gives it. A snapshot then has S device pixels for each logical pixel. |
| `WAYLAND_DISPLAY` | Wayland. |
| `DISPLAY`, with no `WAYLAND_DISPLAY` | X11. |
| macOS | AppKit. |
| Windows | Win32, with Direct3D 12 (`ZTK_RENDERER` as for `ztk`). |

`ZTK_NO_ANIMATION=1` turns the transitions off. `tk windowingsystem` gives `x11` on Linux, `aqua` on macOS, and `win32` on Windows, so a program that tests for `x11`, `win32`, or `aqua` runs the code of its system.

## The wheel ztk-tkinter

`pip install` of the wheel makes the stock `_tkinter` of a Python use libztk, with no change to the Python install (ztk#886, ztk#890). Build it from the libraries of each level:

```sh
zig build libztk -Dtcl-api=8.6 -Doptimize=ReleaseFast -p out
zig build libztk -Dtcl-api=9.0 -Doptimize=ReleaseFast -p out
zig-out/bin/ztk --headless tools/libztk/wheel.tcl dist out
python3 -m pip install dist/ztk_tkinter-*.whl
python3 -m ztk_tkinter
```

The wheel has the package `ztk_tkinter` (`packaging/python`), the libraries of each level in `ztk_tkinter/lib/LEVEL/`, and `ztk_tkinter.pth`, which calls `ztk_tkinter.install()` at the start of each Python. `install()` puts a finder at the front of `sys.meta_path`. At the first import of `_tkinter`, the finder reads the file of the stock module and finds the level that it links, by the first match in this order: `libtcl9.1` or `tcl91.dll` gives 9.1, `libtcl9.0` or `tcl90.dll` gives 9.0, and `libtcl8.6`, `tcl86t.dll`, or `Tcl.framework/Versions/8.6` gives 8.6. It loads our Tcl library and then our Tk library of that level, with `ctypes.CDLL(path, mode=RTLD_GLOBAL)` on Linux and `ctypes.WinDLL(path)` on Windows. Then the import goes on: the stock module loads, and the system gives it the libraries in memory, by their names. A module with no match, or a level with no libraries in the wheel, leaves the stock Tk, with one warning on stderr.

`python -m ztk_tkinter` prints the level, the stock module, and our libraries. `ZTK_TKINTER=0` gives the stock Tk.

`tools/libztk/wheel.tcl` reads the platform from the libraries: `win_amd64` for DLLs of x86-64, and `manylinux_2_28_x86_64` or `manylinux_2_28_aarch64` for ELF libraries. Its version is the one of `build.zig.zon`, in the form of PEP 440. The Python 3.14 of python.org imports five `mp_*` functions from `libtommath.dll`: the wheel has no `libtommath.dll`, and the stock one works with the bignums of libztcl. The package keeps the name ztk-tkinter until the owner names it (#223).

`tests/ztk-tkinter.sh WHEEL PYTHON...` tests the wheel in a new venv of each Python: `python -m ztk_tkinter`, `hello.py`, `tclonly.py`, and `photo.py` of `tests/libztk`, our libraries in the module list of the process (`tests/libztk/modules.py`), and the stock ones with `ZTK_TKINTER=0`. `tests/libztk/level.py` checks the level rule with small fake files. The job Test (Windows) of CI runs it with the Python of `actions/setup-python`.

| Python | Tcl and Tk of its `_tkinter` | Result |
|---|---|---|
| python.org 3.13.17, Windows 11 x64 | `tcl86t.dll`, `tk86t.dll` (8.6.15) | Level 8.6, each test passes (2026-12-08). |
| python.org 3.14.10, Windows 11 x64 | `tcl90.dll`, `tcl9tk90.dll`, `libtommath.dll` (9.0.4) | Level 9.0, each test passes (2026-12-08). |
| `actions/setup-python` 3.13.17 and 3.14.10 on the runner `windows-latest` of GitHub Actions | `tcl86t.dll`, `tk86t.dll`; `tcl90.dll`, `tcl9tk90.dll`, `libtommath.dll` | Levels 8.6 and 9.0, each test passes (the job Test (Windows), 2026-12-08). |
| The Microsoft Store Python | | Not run: the host has none. |

## What libztk has

- The Tcl API of libztcl (ztcl `docs/dev/libztcl.md`), with its event loop: `Tcl_DoOneEvent`, `Tcl_CreateTimerHandler`, `Tcl_CreateFileHandler` (not on Windows, as in Tcl), and `Tcl_ThreadQueueEvent` for the calls of other Python threads. Each main window is an event source of that loop (`notify.addSource` of ztcl), so `Tcl_DoOneEvent` runs the windows of ztk and waits for their events.
- `Tk_Init`, `Tk_MainWindow`, `Tk_GetNumMainWindows`, `Tk_MainLoop`, and `Tk_CreateWindow`.
- The photo API of `FindPhoto.3`: `Tk_FindPhoto`, `Tk_PhotoPutBlock`, `Tk_PhotoPutZoomedBlock` (with the zoom 1), `Tk_PhotoGetImage`, `Tk_PhotoBlank`, `Tk_PhotoGetSize`, `Tk_PhotoSetSize`, and `Tk_PhotoExpand`. Pillow's `ImageTk` and matplotlib's TkAgg backend use them.
- The bignum functions of the tommath table of libztcl that `_tkinter` imports, for Python integers past 64 bits.

The Tk stubs table (`Tk_InitStubs`) is not there yet, so a Tk extension that loads with stubs does not load.

## Results

Checked on 2026-11-27 on x86-64 Arch Linux with Python 3.14.8 (the `_tkinter` of the system, against Tcl/Tk 8.6.16), with the headless backend, unless the row says otherwise. The machine had a load of about 20 on 8 cores from other work, so the times are rough.

### The tkinter tests of CPython

The tests of `Lib/test/test_tkinter` and `Lib/test/test_ttk` of CPython 3.14.8, run one file at a time with `python3 -m test -u gui -v` (the system Python has no test package, so the files come from the source release):

| Test file | Tests | Pass on ztk (8.6) | Tests at 9 | Pass at 9.0 | Pass at 9.1 | Pass on Tk 9.1.0 |
|---|---:|---:|---:|---:|---:|---:|
| test_tkinter.test_colorchooser | 3 | 3 | 3 | 3 | 3 | 3 |
| test_tkinter.test_dnd | 11 | 11 | 11 | 11 | 11 | 11 |
| test_tkinter.test_filedialog | 7 | 7 | 7 | 7 | 7 | 7 |
| test_tkinter.test_font | 18 | 15 | 18 | 17 | 17 | 18 |
| test_tkinter.test_geometry_managers | 59 | 42 | 59 | 50 | 53 | 59 |
| test_tkinter.test_images | 40 | 16 | 40 | 29 | 35 | 40 |
| test_tkinter.test_loadtk | 2 | 0 | 2 | 0 | 0 | 2 |
| test_tkinter.test_messagebox | 1 | 1 | 1 | 1 | 1 | 1 |
| test_tkinter.test_misc | 112 | 87 | 112 | 103 | 106 | 111 |
| test_tkinter.test_scrolledtext | 4 | 4 | 4 | 4 | 4 | 4 |
| test_tkinter.test_simpledialog | 23 | 17 | 23 | 23 | 23 | 23 |
| test_tkinter.test_text | 31 | 29 | 31 | 30 | 31 | 31 |
| test_tkinter.test_tkinter_pipe | 2 | 2 | 2 | 2 | 2 | 2 |
| test_tkinter.test_variables | 25 | 22 | 25 | 22 | 22 | 24 |
| test_tkinter.test_widgets | 676 | 421 | 675 | 539 | 655 | 669 |
| test_ttk.test_extensions | 30 | 20 | 29 | 25 | 27 | 29 |
| test_ttk.test_style | 20 | 6 | 20 | 14 | 16 | 16 |
| test_ttk.test_widgets | 348 | 204 | 348 | 282 | 332 | 343 |
| Total | 1,412 | 907 | 1,410 | 1,162 | 1,345 | 1,393 |

A test with subtests counts once. The column Pass counts the lines `ok` of the verbose output, from a ReleaseFast build before the last canvas change of this page (the negative `xview moveto` of a canvas). The first run of the day, before the fixes of this work, passed 834.

The columns of 9.0 and 9.1 come from `tools/libztk/cpython-tests.sh 9.0` and `9.1` (ztk#885): the tests of CPython 3.13.18, the Python of the Linux host, on a Debug build of libztk at each level, with the `_tkinter` of `tools/libztk/tkinter9.sh`. The last column is the same run on the Tcl/Tk 9.1.0 of tcl.tk in a private Xvfb: 16 tests are skipped, and one fails, because the Python of that host has no tkinter of its own. The tests that fail only on ztk are in ztk#2515 (types of values), ztk#2516 (options), ztk#2517 (error texts), and ztk#2518 (behavior). That release has 1,410 tests, so the column Tests at 9 differs from the 8.6 column in two files. `tests/libztk/tk9.py` checks the differences of Tcl/Tk 9 that a tkinter program sees: a read with `-profile strict`, `~` and `file home`, `set` in a namespace, the index arithmetic of listbox, text, and entry, `tk windowingsystem`, and a class name out of the BMP.

On the Tk 8.6.16 of the system in a private Xvfb, all 1,412 tests pass and 35 are skipped. Most failures on ztk are differences of ztk itself, the same with or without Python: an option value that `wish` rejects and ztk accepts, the text of an error. A read of an option gives a value of the type of Tk: `width=402` gives the int 402, `padding=0` of a `ttk` widget gives `(0,)`, and `onvalue=3` gives the int 3 ([#2515](https://github.com/beetlebugorg/ztk/issues/2515)).

These reads still differ from Tk:

- An int in an option of text, such as `text=7`, comes back as the string `'7'`.
- The id and the text of a row of a `Treeview`, the text of a heading, and the label of a menu entry come back as strings.
- The string `"3"` in `onvalue`, `offvalue`, `value`, `tristatevalue`, or the `height` of a `ttk` combobox comes back as the int 3. ztcl reads the word `3` of a command as an int.
- The `bytes` of `data` of a `PhotoImage` and of the id of a tree item come back as a string.
- `font` gives a string, where Tk gives an object with the `typename` `font`.

### Programs

Each program ran unchanged with `ZTK_HEADLESS=1`. `ZTK_SCRIPT` sourced a script that wrote a snapshot of each window after some seconds and then called `exit`.

| Program | Result |
|---|---|
| IDLE (`python3 -m idlelib`) | The shell window opens with its menus, the banner, and the prompt. |
| turtledemo viewer (`python3 -m turtledemo`) | The window opens with its menus, the code pane, and the canvas. |
| turtle demos (`python3 -m turtledemo.NAME`), 19 of them | Each starts and gives a snapshot with no Python error. clock, bytedesign, rosette, and tree finish in the time of the run. The drawing is slower than on Tk. |
| The first example of the tkinter docs, and the feet to meters example of the Tk tutorial | Both work. |
| Pillow `ImageTk.PhotoImage` | The image shows. `ImageTk.getimage` gives the pixels back with the alpha of Tk. |
| A widget-heavy window (`tests/libztk/widgets.py`) | The notebook, 200 widgets, a treeview of 500 rows, and a text show. |
| matplotlib with TkAgg | Not checked: matplotlib asks for a running X or Wayland display, and these runs were headless. |
| SaVi 1.6.0 (a C program of Tk) | Works. See [Runs on ztk](apps.md). |

![IDLE on ztk](site/shots/app-python-idle.png)

![The clock of the turtle demos on ztk](site/shots/app-python-turtle-clock.png)

![The feet to meters example on ztk](site/shots/app-python-feet.png)

![A Pillow image in a label on ztk](site/shots/app-python-pillow.png)

### Speed and memory

The time from `import tkinter` to the first `update` of a `Tk()`, and the time to make a window with a notebook of 200 widgets in a form, a treeview of 500 rows, and a text of 200 lines (`tests/libztk/widgets.py`), each the median of 5 runs of `tools/libztk/bench.sh` in a private Xvfb (libztk on the X11 backend). The memory is the largest resident set of the process. libztk is a ReleaseFast build.

| | Tk 8.6.16 | libztk |
|---|---:|---:|
| Startup | 0.083 s | 0.068 s |
| Memory after startup | 20,156 KB | 24,364 KB |
| Widget-heavy window | 0.128 s | 0.104 s |
| Memory of that window | 28,980 KB | 42,284 KB |

## Known gaps

- `zig build libztk -Dtarget=aarch64-linux-gnu` builds for arm64 Linux, and no test ran that build on an arm64 machine. On Windows, libztcl and libztk build for x86-64 (ztcl 88701d02); no test ran an ARM64 build, and tkinter waits for ztk#890.
- Tcl and Tk 9 have their names and version values (`-Dtcl-api`), and the C ABI of Tcl 9 comes with ztcl#1904, so only the 8.6 libraries run `_tkinter`.
- On macOS, CI runs the C program of `tests/libztk.sh`. The tkinter programs run by hand, with a `_tkinter` from `tools/libztk/build-tkinter.sh`.
- The Tk stubs table (`Tk_InitStubs`) is missing, so a Tk extension built with stubs does not load.
- `exit` from a script during a busy loop of `update` in Python does not end the process.
- `Tcl_GetCommandInfo` comes with ztcl#502; SaVi needs it.
- The `tk` test failures above: options that ztk accepts and Tk rejects, error texts, list and number results of some commands, `send`, and the PRIMARY selection.
