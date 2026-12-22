# Debugging

ztk has tools that look into a running window. Each tool gives its answer as Tcl data or as short lines, so a person, a test, or an agent can read it. Each tool also works with `ztk --headless`, with no display.

| Problem | Tool | Page |
|---|---|---|
| A change moved a widget by a few pixels, and you cannot see where. | `ztk::debug mark` and `ztk::debug diff` | [Visual diffs](debug/visual-diff.md) |
| A test must fail when the window looks different. | A golden picture and `ztk::debug diff -tolerance` | [Visual diffs](debug/visual-diff.md#in-a-test-a-golden-picture) |
| A button does nothing when you click it. | `ztk::tree`, `ztk::inject`, and the trace | [Drive a window](debug/input.md) |
| A widget has the wrong color, state, or text. | `ztk::debug why` and `ztk::debug explain` | [Option sources and geometry](debug/sources.md) |
| A widget has the wrong size or place, or it does not show. | `ztk::debug geometry` | [Option sources and geometry](debug/sources.md#the-geometry-chain) |
| A screen reader says the wrong name, or no name. | `ztk::debug access` | [Accessible nodes](commands/debug.md#accessible-nodes) |
| You do not know what ran for an event. | `ztk::debug trace` and `ztk::debug click` | [Traces](debug/trace.md) |
| A resize or a redraw is slow. | `ZTK_FRAME_STATS=1` | [Slow frames](debug/frames.md) |
| An agent must see and drive the app. | `ztk --mcp app.tcl` | [MCP tools](debug/mcp.md) |
| You want to try the tools on a live form. | Console and Inspect in the page | [Debug a form](debug-a-form.md) |

## Turn on the record

Two parts of `ztk::debug` record only while they are on:

- `ztk::debug sources on` records the source of each option. Put it on the first line of the script, so the record has each `configure` call.
- `ztk::debug trace start` records events, bindings, commands, option writes, geometry passes, and frames.

While they are off, their cost is one test of a flag ([Cost](debug/sources.md#cost)). `ztk::debug click`, `ztk::debug type`, and `ztk --mcp` turn on the trace themselves.

## Run with no display

`ztk --headless app.tcl` runs a script with the headless backend and the CPU renderer. The picture of a window is the same on each platform. These flags help with a bug:

| Option | Description |
|---|---|
| `--screenshot FILE.png` | Writes the last frame at the exit. With no `--exit-after-frames`, the run also ends after 60 s of the clock with no change. |
| `--scale N` | The scale of the window, for example 2 for a sharp picture. |
| `--exit-after-frames N` | Exits with status 0 after N frames. An idle window draws a frame again after each second of the clock, so a timer that draws nothing does not keep the run alive. |
| `--time MS` | Draws the first frame, then moves the clock to MS, for a picture of an animation. |
| `--clock virtual\|real` | The clock of the timers. `real`, the default, follows the clock of the system and waits, as in a window, so an app with a timer that sets itself again uses no full CPU. `virtual` moves the clock to each timer at once, so a run with `after 1000` takes no second and gives the same result each time, as for a seeded run. `--screenshot`, `--exit-after-frames`, `--time`, and `--mcp` use `virtual` by default. |

A headless run ends when no event can come: no timer of `after`, no channel with a handler of `fileevent`, and no other thread. A thread that waits in `thread::wait` counts, so a script that makes a thread ends with `thread::release` of it, or the run waits (ztcl#1254). The blink of a caret does not keep a headless run alive. A run ends when only caret timers are left.

The examples of these pages are in `examples/debug/` of the repository. `tests/debug-examples.sh` runs each one and checks the lines that the pages show.

## Observe a running app

`ztk --observe app.tcl` starts the observe service of ztcl in the app, with the same rules as `ztcl --observe`: a local socket that only the user can open, a token in a file of the user next to it, and no service without the flag. The program prints the address on stderr:

```
ztk: observe at /tmp/ztcl-501/observe-4242.sock
```

`--observe=PATH` gives the socket another path. The socket and the token file go away when the app ends.

`ztcl top PID` reads the service: the interpreters and the threads of the app, with their compute units and memory. A snapshot of a ztk app also has the section `ztk`, at most ten times a second:

| Field | Meaning |
|---|---|
| `frames`, `late`, `slow` | The frames drawn, the frames over 16.7 ms, and the frames over 100 ms |
| `widgets` | The count of widgets |
| `first_frame_us` | The time from the start of the process to the end of the first frame |
| `frame` | The 50th and 99th percentile of the time of a frame over the last 256 frames, in microseconds |
| `stages` | The same for each stage of a frame: `events`, `style`, `layout`, `paint`, `render` |

`ztcl top --json PID` prints the snapshot with the section. `ztk top PID` shows it in a window: see [Watch a running app](observe.md).
