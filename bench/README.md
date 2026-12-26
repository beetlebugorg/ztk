# bench: how fast is a frame

This folder measures the time of the work that a person waits for: a click, a scroll, a resize, a keystroke. `bench.zig` runs many short cases on the headless backend. The Tcl scripts each time one scene, for a closer look at one problem.

## How it works

`zig build bench` compiles `bench.zig` in ReleaseFast. For each case, a `World` has an interpreter, an app, and the headless backend. The case `frame-hover-1000` makes a window with 1,000 widgets, moves the pointer from one button to another, and runs one frame each time. `report` then prints the name, the count of runs, the median, and the 99th percentile in microseconds.

Most cases set `skip_draw`, so they measure the layout and the list of shapes, and leave out the pixels. `cpu-render-demo` measures the pixels alone.

## Which one to run

| To measure | Run |
|---|---|
| Everything | `zig build bench` |
| Resize with `flex` and `grid` | `zig build bench -- flex` |
| A canvas with many items | `zig build bench -- canvas` |
| A finger scroll | `zig build bench -- touch` |
| Pan and zoom of a drawing | `zig-out/bin/ztk --headless bench/canvas-pan.tcl` |
| Pan and zoom of repeated canvas marks | `zig-out/bin/ztk --headless --allow clock,channels bench/canvas-symbols.tcl jumps small` |
| Pan and zoom of chart geometry | [Make and run the chart](#chart-geometry) |
| Zoom and turn of canvas text | `zig-out/bin/ztk --headless bench/canvas-text-zoom.tcl` |
| Scroll of a large text | `zig-out/bin/ztk --headless bench/text-scroll.tcl` |
| Scroll of a long list of widgets | `zig-out/bin/ztk --headless bench/scroll-step.tcl` |
| One change in a full window | `ZTK_FRAME_STATS=1 zig-out/bin/ztk --headless bench/widget-hover.tcl hover` |
| Resize of a real window on Linux | `tclsh tools/flex-resize.tcl` or `tclsh tools/resize-frame.tcl x11` |
| Scroll and drag on a Linux screen with no desktop | `ztk direct perf`, which runs `direct-scroll.tcl` and `direct-drag.tcl` |

`flex-resize.tcl` and `resize.tcl` here only make a window. The tools of the same subject in `tools/` time it. `debug-configure.tcl` measures the cost of the record of option sources, and its top line has the `perf` command.

## Add a case

Copy a block of `main` in `bench.zig`: make the widgets, run the step many times into `buf`, and call `report` with a new name. Keep the names of the old cases, so that old and new results compare.

## What to watch out for

- **Use a release build for the scripts.** `zig build` alone gives a Debug program, which is much slower. Build with `zig build -Doptimize=ReleaseFast`.
- **Compare two builds on the same quiet machine.** The times depend on the computer and on what else runs.
- **`ZTK_FRAME_STATS=1` shows the stages of a frame.** It works with any script and is the first step to find the slow part.
- **No check runs this folder.** The guard of the lander is `tools/speed-guard.tcl`, which times the CPU renderer as ratios.

## Read more

- [The performance review](../docs/dev/perf-review.md): the slow paths and how they were measured.
- [The direct backend and its GPU path](../docs/dev/direct-gpu.md).
- [Performance](https://beetlebug.org/ztk/performance/): the published numbers.

## Canvas marks

For the canvas marks in a window, run `zig-out/bin/ztk --allow clock,channels bench/canvas-symbols.tcl live jumps small`.
After the tour, press Space to repeat it or Escape to close the window.
Add `packed` to time the same tour with a packed drawing.

## Chart geometry

This measures canvas creation, the first paint, and changes to an editable drawing.
It uses the geometry of NOAA ENC US5MA1BH and simple marks drawn for the test.
It leaves out many features. Never use it for navigation.

Get [US5MA1BH from NOAA](https://www.charts.noaa.gov/ENCs/US5MA1BH.zip) and unpack it.
Make the drawing once with Python 3 and GDAL's `ogr2ogr`. Use that same Tcl file on both builds.
The generator reads the base file alone. If NOAA has issued another edition, compare the item counts.

```sh
python3 bench/canvas-enc.py /path/to/US5MA1BH.000 > /tmp/US5MA1BH.tcl
zig-out/bin/ztk --headless --allow file,channels,clock /tmp/US5MA1BH.tcl 12 0
```

Without `ogr2ogr`, a Python wheel of Fiona with the GDAL S57 driver can make the same file.
Use the same NOAA edition on each machine. Compare the file digests with `shasum -a 256`.

```sh
python3 -m venv /tmp/ztk-enc
/tmp/ztk-enc/bin/python -m pip install 'fiona==1.10.1'
/tmp/ztk-enc/bin/python bench/canvas-enc.py --fiona /path/to/US5MA1BH.000 > /tmp/US5MA1BH.tcl
```

The first argument is the number of pans and zooms. A pan moves seven units right and three up.
The second argument asks for five snapshots as base64 PNGs when set to 1.
The times are microseconds. Each row after the first gives the median, 95th percentile and maximum.
Omit `--headless` to measure a window. The time of `update` includes the work and waits of
the caller. Use a GPU trace to measure time on the device.
