# Slow frames

`ZTK_FRAME_STATS=1` measures each frame of the app in five stages. It prints a line for a frame over 100 ms while the app runs, and a table of the times at the exit of the event loop. Use it when a resize, a scroll, or an animation is slow, to find the stage that uses the time.

| Stage | What it has |
|---|---|
| `events` | The input events and their bindings, the `after` and idle scripts, and the `<Configure>` bindings of a resize. |
| `style` | The computed style of each widget that changed. |
| `layout` | The geometry managers: `pack`, `grid`, `place`, and `flex`. |
| `paint` | The scene of the frame: the quads of each widget and each canvas item. |
| `render` | The work of the main thread to give the scene to the renderer. The `draw` line has the time of the render thread. |

## The bug: a slow resize

The chart of `examples/debug/slow-resize.tcl` draws a curve of 20,000 steps. Its `<Configure>` binding deletes the items and makes one line item for each step again, at each step of a resize:

```tcl
proc redraw {} {
    .c delete all
    foreach {x y} [points $::n] {
        .c create line $x $y [expr {$x + 1}] $y -fill #2563eb
    }
}
bind .c <Configure> redraw
```

The script then changes the size of the window in 20 steps, as a person does with the corner of the window. Run it with the stats:

```sh
ZTK_FRAME_STATS=1 ztk --headless --exit-after-frames 1 examples/debug/slow-resize.tcl
```

A frame over 100 ms writes one `slow frame` line to stderr, at most once a second, with or without `ZTK_FRAME_STATS`. `ZTK_SLOW_FRAME=0` turns that line off, for a test that fails on any line on stderr.

These are the first lines and the table, on stderr:

```text
ztk: slow frame 116109 us: events 101071, style 1, layout 1, paint 15031, render 5
ztk: slow frame 234534 us: events 217743, style 1, layout 3, paint 16783, render 4
ztk: slow frame 395339 us: events 378248, style 0, layout 1, paint 17086, render 4
frames: 22
frames: 22
late: 22
first frame: 79927 us
events: count 84, p50 1 us, p99 4169782 us, max 4169782 us
style: count 22, p50 1 us, p99 27 us, max 27 us
layout: count 22, p50 2 us, p99 4 us, max 4 us
paint: count 22, p50 17086 us, p99 30566 us, max 30566 us
render: count 22, p50 5 us, p99 4752 us, max 4752 us
frame: p50 395339 us, p99 3392640 us, max 3392640 us
draw: count 22, replaced 0, p50 9193 us, p99 29045 us, max 29045 us
glyphs: rasterized 64, atlas restarts 0, shelves dropped 0, dropped 0
input to draw: count 0, p50 0 us, p99 0 us, max 0 us
```

Read the table:

- `late: 22` means that each frame needed more than 16,666 microseconds, the time of one frame at 60 frames in each second.
- The stage `events` has a maximum of 4.2 seconds. That is the `<Configure>` binding: it runs `redraw`.
- `paint` needs 17 ms in the middle of the frames, for 20,000 items.

The line `glyphs` counts the glyph images that the run rasterized into the atlas, the restarts of the atlas pages, the shelves of glyphs that the glyph page emptied for new glyphs when it was full, and the glyphs that a frame left out because a page was full. A zoom that asks for a new size at each frame rasterizes each glyph again.

With a `ztk::webview` of the engine `chromium`, the line `chromium` counts the paints of the page and the bytes of their images. On macOS the line `chromium pump` counts the works of the engine on the main thread: the works that ran, the asks for a work with no delay, the asks that a sooner work made useless, the old works that a sooner one replaced, and the wakes of the run loop. A page that is still asks for few works; a count of works near the count of wakes, many times the count of paints, is a loop that keeps the main thread busy (ztk#2402).

The last line, `input to draw`, is the latency of the app: for each drawn frame that shows an input event (a key, a pointer move, a press, a wheel step, a finger), the time from that event to the end of the draw of the frame. Its start is the time of the event that the backend gives, on the monotonic clock of the system, when it is in the last second, and else the time when the app got the event, as for `ztk::inject`. The time from the device to the backend and from the end of the draw to the light of the screen is not in it. This run has no input, so the count is 0. A drag of a finger on a scrolled view gives one count for each frame of the drag.

With `--direct` on the KMS output two lines follow. `input to vblank` is the time from the same input event to the vertical blank at which the frame that shows it appears, from the time stamp of the flip in the kernel: the latency to the light of the screen, but for the scan of the panel. It also gives the period of the blanks, the lead (how long before a blank a frame starts, learned from the time that frames take), and the flips that did not end in 200 ms. Then `direct draw` splits the draw of the render thread: the CPU renderer (which draws only the damage of the frame: the quads that changed and those that read a changed patch of the atlas, on several threads when it is large), the wait for a flip, and the write to the display. The last line names the output and its connector. During a drag the input of a frame is its oldest event, which came about one period before the frame, so a drag gives about one period and the lead.

A line `ztk: slow frame` comes at most once in each second, so a run with many slow frames prints fewer lines than frames.

## The fix

The canvas is at most a few hundred pixels wide, so 20,000 points give no better picture than one point for each pixel. Make one line item, and move its points at a resize:

```tcl
.c create line 0 0 0 0 -fill #2563eb -tags chart
proc redraw {} { .c coords chart [points [winfo width .c]] }
```

With the argument `fix`, the same run gives:

```text
late: 0
events: count 84, p50 1 us, p99 2776 us, max 2776 us
paint: count 22, p50 1912 us, p99 2336 us, max 2336 us
frame: p50 4161 us, p99 5079 us, max 5079 us
```

The times of this page came from a ReleaseFast build of `ztk` on 2026-11-30, on an Intel Core i7-6700K with Linux, with other builds on the same machine. The times change from run to run and from machine to machine. Compare the stages of one run, and compare two runs on the same machine.

## Notes

- The table comes at the exit of the event loop: `--exit-after-frames`, the close of the last window, or a SIGTERM or SIGINT on Linux and macOS (as from `systemctl stop` or Ctrl-C). A third signal ends the app at once. The command `exit` ends the app before the table.
- `tclsh tools/resize-frame.tcl` and `tclsh tools/flex-resize.tcl` of the repository time 300 resizes of a real window on a private X server with the same stats.
- For the widgets that drew again in each frame, use a trace with the kind `frame` ([Traces](trace.md)).

`tests/debug-examples.sh` runs this example and checks the form of the lines.
