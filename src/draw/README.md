# draw: paths, strokes, and pictures

This folder has the vector geometry of ztk. It turns a path, such as the `d` text of an SVG file, into triangles that a renderer can draw. It also has the picture: a list of fills, strokes, texts, and images that keeps its triangles, so a move or a small zoom makes no new ones. Pictures can go out as SVG and PDF, and a page of a PDF can come in as a picture.

The code has no widget and no interpreter. The command `ztk::draw` is in `src/drawcmd.zig`. The canvas uses the same code for its `path` items and for its SVG and PDF output.

## How it works

After `ztk::draw create logo`, the path of `ztk::draw fill logo "M0 0 L40 0 L20 30 Z" -color red`:

1. `cmdDraw` in `src/drawcmd.zig` calls `parse` in `pathdata.zig`. The result is a list of segments with absolute points.
2. `Picture.fill` in `draw.zig` stores a copy of the path and its paint. It makes no triangles yet.
3. A canvas item of the type `picture` shows it. At the paint, `Builder.pictureWith` in `src/scene.zig` goes through the commands of the picture.
4. `Picture.meshOf` makes the triangles at the first use and keeps them. `pathdata.flatten` turns curves into short lines, and `earcut.zig` cuts the area into triangles. For a stroke, `stroke.zig` makes the joins, the caps, and the dashes.
5. The mesh goes into the scene as one quad of the kind `mesh`, and [render](../render/README.md) draws it.

## Where to look

| To change | Open |
|---|---|
| The commands that a picture can hold | `Picture` in `draw.zig`, then `replay` in `src/scene.zig` and each writer |
| The syntax of path data, or arcs and curves | `pathdata.zig` |
| Joins, caps, and dashes | `stroke.zig` |
| The fill of a simple shape | `earcut.zig` |
| A fill by the nonzero or the even-odd rule, and clip paths | `sweep.zig`, through `Picture.fillIn` |
| Text as outlines | `glyphs.zig` |
| Snapping to points and guides | `snap.zig` and `smartguide.zig` |
| SVG output and input | `svg.zig` and `svgread.zig` |
| PDF output and input | `pdf.zig` and `pdfpage.zig` |

## What to watch out for

- `Picture.fill` and `Picture.fillRule` give each ring a depth: a ring of even depth is an outside, and a ring of odd depth is a hole. That is right only for rings that do not cross. The rule of `fillRule` goes only to the SVG and PDF writers. For rings that cross or overlap, use `Picture.fillIn`, which makes the mesh with `sweep.zig`.
- The width of a stroke is in pixels at each zoom. A transform moves the line and keeps the width.
- A mesh is made for one scale, with curves at a quarter of a pixel. `meshOf` makes it again when the scale changes by more than a factor of 2.
- `earcut.zig` is a port of earcut.js and keeps the structure of its source. `stroke.zig` comes from another project of the same author. [The references](../../docs/references/README.md) credit both.
- A new command of a picture needs a form in `replay` of `src/scene.zig`, in `svg.zig`, in `pdf.zig`, and in `boundsIn` of `draw.zig`. Without one of them, that output does not have the command.
- This folder is in the scene layer and imports no widget. Fonts, photos, and pictures by name come from the caller: through `Resolve` in `svg.zig` and `pdf.zig`, and through `PictureRes` in `src/scene.zig`.

## How to test it

```sh
zig build test -Dtest-filter=draw
zig build test -Dtest-filter=pathdata
```

A filter is a text in the name of a test. The filters `sweep`, `snap`, `smartguide`, `svg`, and `pdf` select the tests of the other files. The tests of the command are in `src/tests/drawcmd.zig`, and the pictures `draw-*` are in `tests/golden/`. `tools/pdf-pixels.tcl` compares PDF pages with `pdftoppm`.

## More

- [The design of the drawing API](../../docs/dev/drawing-api.md)
- [`ztk::draw` for users](https://beetlebug.org/ztk/commands/draw/)
- [The pixels of a PDF page](../../docs/dev/pdf-pixels.md)
