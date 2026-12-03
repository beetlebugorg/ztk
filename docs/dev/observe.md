# The observe panel

The design is in ztcl: `docs/dev/observe.md` of the ztcl repository. This page lists the parts in ztk.

- `ztk --observe app.tcl` starts the observe service of ztcl in the app. `ztk observe [TARGET]` opens the window panel. The panel is a normal ztk app on flex layout.
- The ztk part of the data: the frame stages of `src/stats.zig`, the tree of `src/snapshot.zig` (`ztk::tree`), the records of `src/debugtrace.zig`, and the renderer of `src/render/renderer.zig`. Draw counts and GPU memory are new counters in each renderer.
- A chart widget with a sparkline is new in ztk for the panel.
- In a debug build an app can dock the panel in a side pane.
- Tests: `ztk::inject` drives each flow, and headless screenshots compare each screen and state.
- Docs: `docs/observe.md` has each screen in light and dark, made by the site build (`tools/pictures.py`) with the names `observe-SCREEN-STATE-SCHEME.png`.

## Mock-up

`examples/observe-mock/` is a clickable mock-up of the window panel, for a review of the design. It reads no program: `data.tcl` makes up a program with values that move. Run it with `ztk examples/observe-mock/main.tcl`. `charts.tcl` has the canvas charts, the draft of the chart widget. `tests/observe-mock.sh` checks each view, four flows with `ztk::inject`, and the frame time, and `tests/observe-mock.sh shots` writes the pictures in `examples/observe-mock/shots/`.

![The overview: the tree of the program with the state, the compute units, a sparkline, and the memory of each interpreter](../../examples/observe-mock/shots/observe-overview-live-light.png)

![A drill-down from thread2 to the proc ::net::poll, with the running line marked and the sockets of the thread](../../examples/observe-mock/shots/observe-proc-drill-dark.png)

![The traffic of sock5: the request headers with the masked Authorization and Cookie values, and Copy as curl](../../examples/observe-mock/shots/observe-traffic-live-light.png)

![The palette with the text "net po": a fuzzy find over threads, procs, sockets, views, and commands](../../examples/observe-mock/shots/observe-overview-palette-dark.png)

Frame time of the mock-up while its values update at 5 samples a second, 1100x700, headless with the CPU renderer: `ZTK=zig-out-rf/bin/ztk STRICT=1 tests/observe-mock.sh` on a ReleaseFast build, 2026-11-30, Intel Core i7-6700K, load average 4.7 to 5.8 from other jobs. The frame of the UI thread is 6.4 ms at p50 and 13.5 ms at p99. The draw of the render thread is 7.4 ms at p50 and 11.9 ms at p99. A Debug build is about ten times slower.
