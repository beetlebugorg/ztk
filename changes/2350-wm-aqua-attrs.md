<!-- area: Platforms -->
- **`wm attributes` has the attributes of Tk on macOS (#2350):** `-alpha`, `-fullscreen`, `-modified`, `-notify`, `-titlepath`, `-topmost`, `-transparent`, and `-type`, as Tk 8.6.16 gives them on Aqua. `ztk::document` sets `-modified` on macOS, which failed before, and a call of the Zig API crashed.
