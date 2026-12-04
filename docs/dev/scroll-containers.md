# Scroll containers

This is the spec of #767. A container with `overflow-y: scroll` keeps the height of its style, clips its children, and moves them with the wheel, a touch drag, the keys, and a script. Today ztk has no such container: an app puts a frame into a canvas window item and calls `yview`. This page names the decisions and the parts of the work.

## The state on main

- `ztk::style diagnostics` reports `unknown property overflow-y` for the style of the issue, so a style sheet that asks for a scroll gets a line. The report of the issue (beta.7) said that it gave no line.
- `src/scroll.zig` has the scroll of Tk for each widget that scrolls (`View`): `xview` and `yview`, the fractions of `-yscrollcommand`, the ease of a step, the glide of a touchpad, and the move on the render thread (`App.notePartMove`). A scroll container uses it.
- `scene.Builder.pushOffset` moves the origin of the quads that follow, and `pushClip` clips them.

The time of one step of the workaround of the report, measured on 2026-12-04 on Linux with 4 cores of an Intel Xeon at 2.10 GHz, with a ReleaseFast build of main and `ztk --headless`: a canvas with a window item that holds a flex column of 500 rows (two labels and a button each), and `.c yview scroll 40 units` with `-yscrollincrement 1`, then `time {update}`, 60 steps:

| Run | Median | 95th percentile |
|---|---|---|
| 1 | 1.78 ms | 2.02 ms |
| 2 | 1.70 ms | 2.45 ms |
| 3 | 1.85 ms | 2.41 ms |

The script is `bench/scroll-step.tcl`: `ztk --headless bench/scroll-step.tcl`. The app project of the issue measured about 100 ms of layout and up to 200 ms of drawing for one step on a Raspberry Pi. The cause is the same in both: each step moves the window item, so each row gets a new place, a layout, and a paint.

## Decisions

These are closed. A change needs the owner.

1. **The properties.** `overflow`, `overflow-x`, and `overflow-y`, with `visible` (the default), `hidden`, `scroll`, and `auto`. `overflow` with one value sets both axes, and with two values sets x and then y. `hidden` clips and does not scroll by input, and a script can still set the offset. `scroll` and `auto` both scroll. The CSS difference between them is the gutter of a scrollbar, and ztk draws an overlay bar (decision 7), so the two are the same. A Tk option of the same name is not added.
2. **Which widgets.** `frame`, `ttk::frame`, `labelframe`, `ttk::labelframe`, and `toplevel`. Each geometry manager works in it: `flex`, `pack`, `grid`, and `place`.
3. **The content size.** On a scrolled axis, the manager lays out the children in a box whose size is the larger of the box of the container and the requested size of its content. A flex column with `overflow-y: scroll` lays out its items with no limit of height. The requested size of the container itself is the size of its style (`height: 200px`), or else the request of its manager, as today.
4. **The offset is a paint offset.** A scroll changes no geometry. Each child keeps its place in the content, so a scroll step runs no layout. The paint of the container pushes the clip of its box and the offset `-offset`, and paints its children. The step goes to the render thread with `App.notePartMove`, as for a listbox, so the move does not wait for the UI thread.
5. **Coordinates.** Each place that turns the place of a widget into a place in the window adds the offsets of its scrolled ancestors. That is one function, `widget.rootPos`, which replaces the sums of `geom.x` and `geom.y`. Its callers: `winfo rootx` and `rooty`, `dispatch.widgetAt` (the hit test), the focus ring, the place of the text input of the system (IME), the bounds of the accessibility tree, drag and drop, and the place of a menu or a combobox list. `winfo x` and `winfo y` give the place in the content minus the offset, so the value is the place in the parent that the user sees, as in Tk for a child of a canvas window.
6. **Input.**
   - A wheel event goes to the widget under the pointer, as today. When that widget does not scroll itself (a listbox, a text, a canvas, an entry, or a scrollbar scroll themselves), the dispatcher gives the step to the nearest scrolled ancestor. A nested container gets the step until it is at its end, and then the next one gets the rest. The bindings of `<MouseWheel>` of the target run first, as today.
   - A touch drag over a container moves it, with the momentum of `scroll.zig`. A drag that starts on a widget with its own drag (a scale, a scrollbar, a sash, a canvas with a `<B1-Motion>` binding) stays with that widget.
   - The keys: when the focus is in the container, Page Up, Page Down, Home, and End with Control move it. The arrow keys stay with the widget of the focus.
   - A child that gets the focus by Tab and is outside the box scrolls into view, with the ease of a step.
7. **The scrollbar.** An overlay bar on the right edge and the bottom edge, drawn by the container in the colors of the theme. Its thumb shows during a scroll and on hover, and fades out after the delay of the overlay scrollbar of the modern theme (`show_us` in `src/widgets/scrollbar.zig`, 900 ms). It uses the same parts, `::thumb` and `::trough`. A drag of the thumb scrolls. A script that wants a Tk scrollbar uses decision 8.
8. **The script API.** A new command, `ztk::scroll`:
   - `ztk::scroll yview W ?args?` and `xview`, with the forms and the results of `yview` of a Tk widget (`moveto f`, `scroll n units|pages|pixels`, and the fractions with no argument). A unit is 20 logical pixels.
   - `ztk::scroll configure W -yscrollcommand CMD` and `-xscrollcommand`, so that `scrollbar .s -command {ztk::scroll yview .f}` works.
   - `ztk::scroll see W` scrolls each scrolled ancestor of `W` so that `W` is in view.
   - The event `<<Scroll>>` on the container after each change of the offset.
9. **Diagnostics.** A value of `overflow` other than the four is a diagnostic. `overflow` on a widget that is not one of decision 2 is a diagnostic: `overflow on Button has no effect`.
10. **The web build.** The same code, with the wheel and the touch events of the page. The browser gives the momentum of a touchpad (`Platform.systemMomentum`), so the container adds no glide there, as a listbox does.

## Out of scope

- `scroll-snap`, `overscroll-behavior`, and a rubber band at the edges. #824 is the issue of the feel of a fling.
- A sticky child (`position: sticky`).
- A virtual list, which makes only the rows in view (#837).

## Tests

- A picture: a column of 6 rows of 50 pixels in a container of 200 pixels, at the offsets 0 and 100. The rows outside the box are clipped.
- The wheel: `ztk::inject . wheel X Y -3` over a label in the container moves the offset by 3 steps. Over a listbox in the container, the listbox scrolls first, and the container gets the steps when the listbox is at its end.
- A touch drag with `ztk::inject`, and the momentum after it with the test clock.
- The focus: Tab to an entry below the box scrolls it into view, and `winfo rooty` of the entry is inside the box.
- The hit test: a click on a button at the offset 100 runs the button that the picture shows.
- `ztk::scroll yview` with each form, and a Tk scrollbar linked to a container.
- No layout in a step: the count of layout passes (`ZTK_FRAME_STATS`) is the same before and after 10 steps.
- The time of a step of the column of 500 rows of the benchmark of this page, in a container, against the table above.
- The web build: the wheel and a touch drag in `tests/web.sh`.
- A page of the docs with a live example, and a line in `docs/differences.md`.

## The plan

| Step | Work | Estimate |
|---|---|---|
| 1 | The properties, the diagnostics, and the content size in each manager (decisions 1 to 3, 9) | 0.5 day |
| 2 | The paint offset, the clip, and `widget.rootPos` with each caller (decisions 4 and 5), with the picture and the hit test | 1 day |
| 3 | The wheel, the touch drag, the keys, and the focus (decision 6) | 1 day |
| 4 | The overlay scrollbar and `ztk::scroll` (decisions 7 and 8) | 0.5 day |
| 5 | The web build, the time of a step, the docs page, and `docs/differences.md` | 0.5 day |

Each step is one PR with its tests.
