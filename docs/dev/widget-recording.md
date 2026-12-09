# The paint of the widgets through ztk.draw

Step 7 of [drawing-api.md](drawing-api.md), its second part: the paint of a widget writes a `draw.Picture`, and the frame replays the picture while the widget has no change. The goldens do not change: a replay makes the same quads, byte for byte, as the paint.

## Why

- **The time of a frame.** A paint computes the style of each part, lays out the text, and shapes it. A hover over one button paints each widget of the toplevel again today. With a picture, each other widget is a replay: one pass over its commands, with no style and no layout.
- **The nodes of Q235 (step 8).** A node of `ztk::scene` holds a picture. The picture of a widget is the same kind of value.
- **A widget as a picture.** A later step can give the picture of a widget to `ztk::draw`, for a print or an export to SVG or PDF.

The canvas keeps its quads already (`canvas.zig`, by `content_serial`, the scale, and the epoch of the atlas). The pictures of the widgets follow the same rule.

## The recording mode of scene.Builder

`Builder.record: ?*draw.Picture`. While it is set, each call of the Builder adds a command to the picture and adds its quads to the scene as today. One paint fills the picture; the next frames replay it.

The commands of a recording are the calls of the Builder with their arguments as they are, so a replay calls the same functions:

| Call of the Builder | Command | It keeps |
|---|---|---|
| `box` | `box` | the rect and the `BoxStyle` |
| `shadow`, `insetShadow` | `shadow`, `inset_shadow` | the rect, the radii, the border, the `Shadow` |
| `hole` | `hole` | the rect, the radii, the material |
| `flareBand` | `flare` | the rect, the center, the radii, the color |
| `text` | `text` | the font and a copy of the glyphs of the run, the point, the color |
| `textTurned` | `text_turned` | the same, with the turn and the origin in device pixels |
| `image` | `image` | the rect, the place in the image page, the opacity |
| `external` | `external` | the rect, the id and the size of the external image, the opacity |
| `imageTiles` | `image_tiles` | the key, the size, and the pixels of the photo, the rect in device pixels, the opacity, the filter |
| `meshDevice` | `mesh` | a copy of the mesh, the color, the opacity, the half width, the clip in device pixels |
| `pushOffset`, `popOffset` | `offset`, `pop_offset` | the offset |
| `pushClip`, `popClip` | `clip`, `pop_clip` | the rect |

- The rects are in logical pixels from the offset of the Builder, as the calls have them, so a widget that moves replays at its new place.
- The commands are in `src/record.zig` (`scene.Recording`), next to the Builder: they keep types of the scene, and `src/draw/` has none. A mesh, the rect of `imageTiles`, and the origin of `textTurned` are in device pixels; the command keeps them as they are, with the device origin at the call, and a replay at another origin moves them by the difference, so a replay at the same origin keeps each value.
- The `BoxStyle` of a recording is the `BoxStyle` of the call. `Picture.rect` of the public API stays as it is.
- A `text` keeps the glyphs of the run, so a replay shapes no text. The font is a pointer into the cache of fonts (`text/font.zig`), which keeps each font until the app ends.
- An `image` keeps a place in the image page, so a restart of the atlas (`Atlas.epoch`) makes it stale. An `image_tiles` keeps the pixels of the photo; a new version of the photo invalidates the widget that shows it.
- A call that a replay cannot make (`pushNode`, `pushClipIn`, `pictureWith`, `meshPaint`) marks the recording broken, and a broken recording is no picture.
- A call made inside another call (the commands of a picture, the tiles of an image) adds no command of its own.
- These commands are for the widgets of ztk. `ztk::draw` and the bindings do not get them.

## When a picture is stale

A widget keeps its picture with a key (`record.Key`): `paint_serial`, the size of the widget, the scale, `app.styles.generation`, `Atlas.epoch`, the clip at the start of the paint from the device origin of the widget, `Builder.cull`, and `Class.paint_key`. Each `invalidate` of the widget changes `paint_serial`, a scroll too; a new stylesheet, scheme, or accent invalidates each widget (`Dirty.sheet`). A new font or a change of a named font (`fontcmd.changed`) changes `app.styles.generation`. A picture with another key is painted again.

- `Class.paint_key` is a part of the key for a paint that reads another widget: a segmented radiobutton rounds its corners by the places of its neighbors (`check.segmentJoins`).
- A paint that asks for the next frame (`app.anim_more`: a spring of an elastic edge, a spinner, a move) reads the clock, and keeps no picture. So does a paint that moves a part (`part_move`).
- The peers of a text share the text, the tags, and the embeds, so a change through one invalidates each peer (`text.repaint`).

A class whose paint reads another state that `invalidate` does not cover has `record = false` in its `Class`, and paints as today; no class needs it after step 2. A widget with a running animation (`paintOwn` with stops) paints as today.

## The check

`ZTK_RECORD_CHECK=1` paints each widget two times, once with the picture and once without, and compares the quads, the mesh points, and the indices byte for byte. A difference prints the path and the class of the widget and the first quad that differs, and fails the frame in a test build (`error.RecordMismatch`). The paint stays in the scene. The full suite runs with the check on, on Linux and on Windows, before the recording is the default. A widget that fails the check gets `record = false` or a fix of its key.

## Steps

Each step is one PR from main.

1. The commands of the recording in `src/record.zig`, `Builder.record`, and the replay. A unit test for each command: the scene of a paint and the scene of its replay are equal. No widget records. Done (the ztk PR of the recording).
2. The pictures of the widgets in `App.paintOwn`, with the key above, off unless `ZTK_RECORD=1`. The check of `ZTK_RECORD_CHECK=1`, the `record` field of `Class`, and the full suite with the check on. Done (the ztk PR of the pictures of the widgets): on Windows the suite passes with `ZTK_RECORD_CHECK=1`, with no difference. The check found three causes, each fixed: a scroll changed no serial (now `paint_serial`), the corners of a segmented radiobutton (`paint_key`), and an embed or a tag of a text through one peer (each peer is invalidated); and a spring of an elastic edge reads the clock (no picture with `anim_more`).
3. The recording on by default. A benchmark `bench/widget-hover.tcl`: `examples/gallery.tcl` with a hover over one button, then a scroll of its text, each with its frame. The time of the paint (`app.stats`, the `paint` stage) before and after, on the CPU renderer, in [drawing-api.md](drawing-api.md). Done (the ztk PR of the recording by default): `ZTK_RECORD=0` turns it off, for the program and the tests. On Windows the paint stage of a hover goes from 1.98 ms to 0.16 ms, and of a scroll from 1.94 ms to 0.17 ms.
