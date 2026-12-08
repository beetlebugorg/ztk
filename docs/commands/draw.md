# `ztk::draw`

Makes named pictures of the drawing API: fills and strokes of paths. A canvas item of the type `picture` shows a picture at a point.

A picture keeps the triangles of each path after the first frame. A move, a scroll, or a `-transform` of an item makes no new triangles, and the GPU draws them. Use a picture for a symbol that shows many times, a chart, or a shape that a canvas polygon cannot give: curves, holes, round joins, and dashes in pixels.

## Synopsis

```tcl
ztk::draw create NAME
ztk::draw fill NAME PATHDATA ?-color COLOR? ?-opacity N?
ztk::draw stroke NAME PATHDATA ?-color COLOR? ?-width N? ?-cap CAP? ?-join JOIN? ?-miterlimit N? ?-dash LIST? ?-opacity N?
ztk::draw clear NAME
ztk::draw delete NAME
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
| `clear NAME` | subcommand | | Removes each fill and stroke of the picture. |
| `delete NAME` | subcommand | | Removes the picture. An item that shows it draws nothing. |
| `names` | subcommand | | The names of the pictures, in the order of their creation. |
| `info NAME` | subcommand | | A dict: `commands`, the count of fills and strokes, and `bbox`, the box in the units of the picture. |

The point 0 0 of the picture is at the point X Y of the item. The `-transform` of the item applies after that move, as for each other item and as in SVG: a turn about the item's own point is the matrix of the turn with that point in its last two numbers.

## Return value

`create` gives NAME. `names` gives a list. `info` gives a dict. The others give an empty string.

## Errors

| Error | When |
|---|---|
| `picture "NAME" already exists` | `create` with the name of a picture. |
| `picture "NAME" does not exist` | No picture has the name. |
| `bad path data "TEXT"` | PATHDATA is not path data of SVG. |
| `bad option "OPTION": must be ...` | An option that the subcommand does not take. |
| `bad cap "CAP"`, `bad join "JOIN"` | A value that is not in the list. |

## Platforms

All platforms and the headless backend. The GPU renderers (Vulkan, Metal, Direct3D 12, WebGL 2, WebGPU) and the CPU renderer draw the triangles of a picture. The command needs no capability.

## Example

```tcl
ztk::draw create star
set d {M 0 -40 L 12 -12 L 40 -12 L 18 6 L 26 36 L 0 18 L -26 36 L -18 6 L -40 -12 L -12 -12 Z}
ztk::draw fill star $d -color #e0a020
ztk::draw stroke star $d -color #303030 -width 2 -join round
canvas .c -width 300 -height 120 -bg white
pack .c
foreach x {60 150 240} { .c create picture $x 60 -picture star }
```

## See also

- The Zig API, the C ABI, Go, and Rust have the same calls: `drawCreate`, `drawFill`, `drawStroke`, `drawClear`, `drawDelete`, and `drawNames` (`ztk_draw_create` in C, `DrawCreate` in Go, `draw_create` in Rust). In Zig, `ui.picture(name)` gives the `Picture` itself, and `ui.pictureChanged()` paints each canvas again.

- [`canvas`](../widgets/canvas.md): the item type `picture`, and the item `path` for one path with the options of an item.
