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
| `text` | `run` | the font, the bytes of the text, the point, the color |
| `textTurned` | `run_turned` | the same, with the turn |
| `image`, `imageTiles` | `photo` | the serial and the version of the photo, the rect, the opacity, the filter |
| `meshDevice`, `meshPaint` | `mesh` | a copy of the mesh, the paint, the opacity, the half width |
| `pushOffset`, `popOffset` | `offset`, `pop_offset` | the offset |
| `pushClip`, `pushClipIn`, `popClip` | `clip`, `clip_in`, `pop_clip` | the rect |
| `pictureWith` | `picture` | the picture and the matrix |

- The points are in logical pixels from the origin of the widget, so a widget that moves replays at its new place. A mesh is in device pixels from the device origin of the widget, so it needs the same scale.
- The `BoxStyle` of a recording is the `BoxStyle` of the call. `Picture.rect` of the public API stays as it is.
- A `run` keeps the font and the bytes; the replay shapes them again through `shape.cached`, a lookup in the cache of runs. A recording keeps no place in the atlas, so a restart of the atlas leaves each picture valid.
- A `photo` keeps the serial of the photo. The replay finds the photo, and a new version of it makes the picture stale.
- These commands are for the widgets of ztk. `ztk::draw` and the bindings do not get them.

## When a picture is stale

A widget keeps its picture with a key: `content_serial`, the size of the widget, the scale, and `app.styles.generation`. Each `invalidate` of the widget changes `content_serial`, except a scroll; a new stylesheet, scheme, or accent invalidates each widget (`Dirty.sheet`). A new font or a change of a named font (`fontcmd.changed`) changes `app.styles.generation`. A picture with another key is painted again.

Some paints read a state that `invalidate` does not cover: the time (the insert cursor, a spinner, a transition), `paint_override` of an animation, and the focus of another widget. A class with such a paint has `record = false` in its `Class`, and paints as today. A widget with a running animation (`paintOwn` with stops) paints as today and drops its picture.

## The check

`ZTK_RECORD_CHECK=1` paints each widget two times, once with the picture and once without, and compares the quads byte for byte. A difference fails the frame with the name of the widget and the first quad that differs. The full suite runs with the check on, on Linux and on Windows, before the recording is the default. A widget that fails the check gets `record = false` or a fix of its key.

## Steps

Each step is one PR from main.

1. The commands of the recording in `src/draw/draw.zig`, `Builder.record`, and the replay. A unit test for each command: the scene of a paint and the scene of its replay are equal. No widget records.
2. The pictures of the widgets in `App.paintNode`, with the key above, off unless `ZTK_RECORD=1`. The check of `ZTK_RECORD_CHECK=1`, the `record` field of `Class`, and the full suite with the check on.
3. The recording on by default. A benchmark `bench/widget-hover.tcl`: `examples/gallery.tcl` with a hover over one button, then a scroll of its text, each with its frame. The time of the paint (`app.stats`, the `paint` stage) before and after, on the CPU renderer, in [drawing-api.md](drawing-api.md).
