# The observe panel

The design is in ztcl: `docs/dev/observe.md` of the ztcl repository. This page lists the parts in ztk.

- `ztk --observe app.tcl` starts the observe service of ztcl in the app. `ztk observe [TARGET]` opens the window panel. The panel is a normal ztk app on flex layout.
- The ztk part of the data: the frame stages of `src/stats.zig`, the tree of `src/snapshot.zig` (`ztk::tree`), the records of `src/debugtrace.zig`, and the renderer of `src/render/renderer.zig`. Draw counts and GPU memory are new counters in each renderer.
- A chart widget with a sparkline is new in ztk for the panel.
- In a debug build an app can dock the panel in a side pane.
- Tests: `ztk::inject` drives each flow, and headless screenshots compare each screen and state.
- Docs: `docs/observe.md` has each screen in light and dark, made by `tools/shots.sh` with the names `observe-SCREEN-STATE-SCHEME.png`.
