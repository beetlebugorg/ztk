# `ztk::draw`

Makes named pictures of the drawing API: fills and strokes of paths, rects, texts, images, states, and other pictures. A canvas item of the type `picture` shows a picture at a point.

A picture keeps the triangles of each path after the first frame. A move, a scroll, or a `-transform` of an item makes no new triangles, and the GPU draws them. Use a picture for a symbol that shows many times, a chart, or a shape that a canvas polygon cannot give: curves, holes, round joins, and dashes in pixels.

## Synopsis

```tcl
ztk::draw create NAME
ztk::draw fill NAME PATHDATA ?-color COLOR? ?-opacity N?
ztk::draw stroke NAME PATHDATA ?-color COLOR? ?-width N? ?-cap CAP? ?-join JOIN? ?-miterlimit N? ?-dash LIST? ?-opacity N?
ztk::draw rect NAME X Y WIDTH HEIGHT ?-color COLOR? ?-radius RADII? ?-smooth BOOL? ?-borderwidth N? ?-bordercolor COLOR? ?-opacity N?
ztk::draw text NAME X Y TEXT ?-font FONT? ?-color COLOR? ?-opacity N?
ztk::draw image NAME PHOTO X Y WIDTH HEIGHT ?-opacity N? ?-nearest BOOL?
ztk::draw push NAME ?-transform MATRIX? ?-clip RECT? ?-opacity N?
ztk::draw pop NAME
ztk::draw picture NAME OTHER ?-transform MATRIX?
ztk::draw clear NAME
ztk::draw delete NAME
ztk::draw render NAME PHOTO WIDTH HEIGHT ?-scale N?
ztk::draw svg NAME WIDTH HEIGHT
ztk::draw pdfpage NAME DOC PAGE ?-scale S?
ztk::draw names
ztk::draw info NAME
PATHNAME create picture X Y -picture NAME ?-transform MATRIX? ?-tags TAGS? ?-state STATE?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `create NAME` | subcommand | | Makes an empty picture. NAME is not empty and is not the name of a picture. |
| `fill NAME PATHDATA` | subcommand | | Adds the fill of a path. A ring inside an odd count of other rings is a hole. |
| `stroke NAME PATHDATA` | subcommand | | Adds the stroke of a path. |
| `PATHDATA` | SVG path data | | The text of the attribute `d` of SVG: `M L H V C S Q T A Z` and their relative forms. |
| `-color COLOR` | color | black | A color of Tk or `#rrggbbaa`. |
| `-opacity N` | 0 to 1 | 1 | The opacity of the fill or the stroke. |
| `-width N` | pixels | 1 | The width of the line, in pixels at each zoom. |
| `-cap CAP` | `butt`, `round`, `square` | `butt` | The ends of an open subpath. |
| `-join JOIN` | `miter`, `round`, `bevel` | `miter` | The corners. A miter longer than `-miterlimit` times the width is a bevel. |
| `-miterlimit N` | 1 or more | 4 | The limit of a miter. |
| `-dash LIST` | pixels | | Lengths on and off. |
| `rect NAME X Y WIDTH HEIGHT` | subcommand | | Adds a box. The renderers draw it as one quad, as the box of a widget. |
| `-radius RADII` | units | 0 | One radius, or four: top-left, top-right, bottom-right, and bottom-left. |
| `-smooth BOOL` | boolean | 0 | Smooth corners (superellipses), as `corner-shape: squircle`. |
| `-borderwidth N` | units | 0 | The width of the border, inside the box. |
| `-bordercolor COLOR` | color | black | The color of the border. |
| `text NAME X Y TEXT` | subcommand | | Adds a line of text with the left end of its base line at X Y. The picture shapes it at each scale. |
| `-font FONT` | font | `TkDefaultFont` | A font of Tk: a named font or a description such as `{Helvetica 12 bold}`. |
| `image NAME PHOTO X Y WIDTH HEIGHT` | subcommand | | Adds the photo image PHOTO stretched to the rect. A name with no photo is left out. A photo larger than 1022 pixels on a side draws as tiles of 126 pixels, the tiles in view only; more than 32 of them in view leave it out. The photos in view share a page of 1024 x 4096 pixels, about 45 photos of 256 x 256: a photo that finds no room is not drawn, and a line on stderr gives the count. |
| `-nearest BOOL` | boolean | 0 | The nearest pixel of the photo for each pixel, so each pixel of the photo is a sharp block. With 0 the filter is bilinear. |
| `push NAME` | subcommand | | Starts a state for the next commands, until its `pop`. States nest. |
| `-transform MATRIX` | 6 numbers | `1 0 0 1 0 0` | `a b c d e f`, as the `-transform` of a canvas item. It applies inside the transform of the push. |
| `-clip RECT` | `X Y WIDTH HEIGHT` | | Clips the next commands to the rect, in the units at the push, before its transform. A turned clip clips to the box around it. |
| `-opacity N` (push) | 0 to 1 | 1 | Multiplies the opacity of each next command. Each command blends alone, so overlapping commands show through each other. |
| `pop NAME` | subcommand | | Ends the last state. A pop with no push is ignored. |
| `picture NAME OTHER` | subcommand | | Draws the picture OTHER, by its name at each frame, inside the picture. OTHER keeps its own triangles, so a symbol makes them once. A picture inside pictures stops at 8 levels. |
| `clear NAME` | subcommand | | Removes each command of the picture. |
| `delete NAME` | subcommand | | Removes the picture. An item that shows it draws nothing. |
| `render NAME PHOTO WIDTH HEIGHT` | subcommand | | Draws the picture into the photo image PHOTO with the CPU renderer. The photo gets WIDTH by HEIGHT units (1 to 4096), with the point 0 0 of the picture at its top-left corner. A pixel where the picture draws nothing is clear. |
| `-scale N` | 1, 2, or 3 | 1 | The pixels for each unit. The photo gets the density N, so a widget shows it at WIDTH by HEIGHT. |
| `svg NAME WIDTH HEIGHT` | subcommand | | Gives the picture as an SVG document of vectors, WIDTH by HEIGHT units, with the point 0 0 of the picture at its top-left corner. A fill is a path with the even-odd rule. A stroke keeps its width in pixels at each zoom (`vector-effect="non-scaling-stroke"`). A text is a `<text>` with the family, the size, the weight, and the slant of its font. An image is an `<image>` with the PNG of the photo in a data URI. A push is a group with its transform, its opacity, and its clip. |
| `pdfpage NAME DOC PAGE ?-scale S?` | subcommand | | Sets the picture to page PAGE, from 1, of DOC, a document of `ztcl::pdf open` or `create`. The corner of the crop box at the top left is at 0 0, and one point is S pixels (default 1). The picture has each fill with its rule, each stroke, each glyph as one image of the glyph atlas (the outline of a turned, skewed, stroked, or clip glyph), the clip paths of the page, the opacity of its transparency groups, and each image as a photo `::ztk::priv::pdf::NAME::K`. A clip path clips an image only to the box of the path. A shading is bands and cells of flat color in its clip. The rotation of the page is not drawn yet. A stroke keeps its width at the scale of the command, so a new scale needs the command again. |
| `names` | subcommand | | The names of the pictures, in the order of their creation. |
| `info NAME` | subcommand | | A dict: `commands`, the count of commands, and `bbox`, the box in the units of the picture: the paths, the rects, the images, and the start of each text, through the transforms of the states, with no clip. |

A rect, a text, and an image stay quads while the transform keeps the axes. Under a turn a rect is triangles with round corners, a text turns with it, and an image is left out. A text needs the same scale on both axes and no mirror.

The point 0 0 of the picture is at the point X Y of the item. The `-transform` of the item applies after that move, as for each other item and as in SVG: a turn about the item's own point is the matrix of the turn with that point in its last two numbers.

## Return value

`create` gives NAME. `pdfpage` gives the width and the height of the page in pixels. `names` gives a list. `info` gives a dict. The others give an empty string.

## Errors

| Error | When |
|---|---|
| `picture "NAME" already exists` | `create` with the name of a picture. |
| `picture "NAME" does not exist` | No picture has the name. |
| `bad path data "TEXT"` | PATHDATA is not path data of SVG. |
| `bad option "OPTION": must be ...` | An option that the subcommand does not take. |
| `bad cap "CAP"`, `bad join "JOIN"` | A value that is not in the list. |
| `bad radius "TEXT": must be 1 or 4 numbers` | `-radius` with another count. |
| `bad transform "TEXT": must be a list of 6 numbers` | `-transform` that is not 6 numbers. |
| `bad clip "TEXT": must be a list of 4 numbers` | `-clip` that is not 4 numbers. |
| `can not find document "DOC"` | `pdfpage` with a name that is no document of `ztcl::pdf` (error code `ZTCL PDF HANDLE`). |
| `the document has no page N` | `pdfpage` with a page out of range (`ZTCL PDF INDEX`). |
| `the scale must be more than 0 and at most 64` | `pdfpage` with another `-scale`. |

## Platforms

All platforms and the headless backend. The GPU renderers (Vulkan, Metal, Direct3D 12, WebGL 2, WebGPU) and the CPU renderer draw the triangles of a picture. The command needs no capability. `pdfpage` needs the package `ztcl::pdf` for its document.

## Example

```tcl
ztk::draw create star
set d {M 0 -40 L 12 -12 L 40 -12 L 18 6 L 26 36 L 0 18 L -26 36 L -18 6 L -40 -12 L -12 -12 Z}
ztk::draw fill star $d -color #e0a020
ztk::draw stroke star $d -color #303030 -width 2 -join round
canvas .c -width 300 -height 120 -bg white
pack .c
foreach x {60 150 240} { .c create picture $x 60 -picture star }

# A badge: a box with a border, a label, and the star at half its size.
ztk::draw create badge
ztk::draw rect badge 0 0 120 36 -color #fff8e0 -radius 8 -borderwidth 2 -bordercolor #e0a020
ztk::draw push badge -transform {0.4 0 0 0.4 18 18}
ztk::draw picture badge star
ztk::draw pop badge
ztk::draw text badge 40 23 "Gold" -font {Helvetica 12 bold}
.c create picture 90 80 -picture badge
```

## See also

- The Zig API, the C ABI, Go, and Rust have the same calls: `drawCreate`, `drawFill`, `drawStroke`, `drawRect`, `drawText`, `drawImage`, `drawPush`, `drawPop`, `drawPicture`, `drawClear`, `drawDelete`, and `drawNames` (`ztk_draw_rect` in C, `DrawRect` in Go, `draw_rect` in Rust). In Zig, `ui.picture(name)` gives the `Picture` itself, with `rect`, `text`, `image`, `push`, `pop`, and `picture` (by pointer or by name), and `ui.pictureChanged()` paints each canvas again.

- [`canvas`](../widgets/canvas.md): the item type `picture`, and the item `path` for one path with the options of an item.
