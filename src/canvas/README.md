# canvas: the canvas widget

The canvas shows items that a script creates: lines, shapes, texts, images, and other widgets at a place. It has all the subcommands of the Tk canvas. ztk adds what a drawing program needs: layers, transforms, paths, gradients, zoom, snapping, undo, and export to SVG and PDF.

`canvas.zig` has the widget class, its options, the item record (`ItemT`), and the state of one canvas (`Data`). Each other file has one concern.

## How it works

The path of `.c create rectangle 10 10 60 40 -fill red`:

1. `subcommand` in `canvas.zig` calls `around` in `changes.zig`, which runs the subcommand. When the undo history or `<<CanvasChanged>>` is on, `around` also records what the subcommand changed.
2. `subcommands.zig` finds `create` and calls `createItem` in `create.zig`. The item gets the next id, a slot (`store.zig`), its coordinates (`coords.zig`), and a style record that items with equal options share (`styles.zig`).
3. `order.zig` puts the item on top of the display order, and `changed` asks for a paint.
4. In the next frame, `paintCanvas` in `canvas.zig` finds the items in view and calls `Painter.item` (`painter.zig`) for each one. The painter adds quads to the scene.

A click comes in through `itemEvent` in `events.zig`. `pick` finds the top item under the pointer by its true shape, and `runItem` runs the bindings of its tags. `deliver` in `src/bind.zig` calls `itemEvent` first and runs the bindings of the widget after it, so the item bindings run first, as in Tk.

## Where to look

| To change | Open |
|---|---|
| An option of an item, its default, or its parse | `items.zig` |
| The drawing of an item | `itemPaint` in `painter.zig` |
| A subcommand of Tk | `subcommands.zig`. The searches are in `search.zig`, and the text edits in `textedit.zig` |
| A subcommand of ztk | Its own file: `transformcmd.zig`, `pathcmd.zig`, `paintcmd.zig`, `viewcmd.zig`, `snapcmd.zig`, `pickcmd.zig`, `layers.zig`, `history.zig`, `bulk.zig` |
| Which item gets a click | `hits` and `pick` in `events.zig`, and `itemDist` in `search.zig` |
| Scroll and zoom | `view.zig` and `viewcmd.zig` |
| Tags and tag expressions | `tags.zig`, `tagsets.zig`, `tagindex.zig` |
| The speed with many items | `spatial.zig` (the items in a box), `order.zig`, `store.zig` |
| SVG, PDF, or PostScript output | `export.zig`, `postscript.zig`, `tkps.zig` |
| The tools of an editor (`ztk::canvas`) | `editor.zig`, `dragsnap.zig`, `rulers.zig` |

## What to watch out for

- An item binding can delete the item and can destroy the canvas. After `runItem`, check `w.alive()`, and do not use an old item pointer. The memory of a destroyed widget stays until the outermost `App.leave`. The slot of a deleted item is free at once, and the next `create` can use it.
- After a change of an item, call `touch` (`extent.zig`). It marks the box of the item as stale, also in the spatial index, and asks for a paint. A stale box gives missing pixels and wrong clicks.
- A new subcommand that changes items also goes in `plan` of `changes.zig`. Without it, undo and `<<CanvasChanged>>` miss the change.
- The painter keeps the quads of a shape under a key (`shapeKey` in `painter.zig`). The comment of `shapeKey` gives the rule: the key has each input of `itemPaint`. A new option that changes the pixels goes in the key, or the shape keeps its old quads.
- `coords()` gives a slice of a shared pool (`coords.zig`). `setCoords` with another count of numbers gives the item a new slice, so read `coords()` again after it.
- The coordinates are canvas units. The zoom and the scale of the screen come in at the paint. A pointer position goes through `toCanvas` in `view.zig`.
- The names, defaults, and error messages follow real `wish`. Compare with it before you change one.

## How to test it

```sh
zig build test -Dtest-filter=canvas
tests/canvas-diff.sh
```

The unit tests are in `src/tests/canvas.zig` and in the files here. `tests/canvas-diff.sh` needs a build (`zig build`). It runs the scripts of `tests/canvas/` in `ztk --headless` and compares the output of each with the saved output of Tk. `tests/canvas-pixels.sh WISH91` compares the pixels with a `wish` of Tk 9.1 from `tools/build-tk9.sh`. `zig build bench -- canvas` measures the speed.

## More

- [The canvas page for users](https://beetlebug.org/ztk/widgets/canvas/)
- [The plan of the drawing features](../../docs/dev/canvas-scene.md). The file headers here name its tickets. Its section "the state today" is from before the work.
- [The canvas against the manual of Tk](../../docs/dev/canvas-audit.md)
- The geometry of paths and snaps is in [draw](../draw/README.md).
