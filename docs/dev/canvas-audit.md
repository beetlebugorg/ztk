# The canvas against the manual of Tk 9.1

ztk#853: the canvas of ztk implements each part of the manual page of
the canvas of Tk 9.1 (`doc/canvas.n` of tk9.1.0). This page lists each
part with its state against `wish` 9.1.0, and the check of it.

## How a part is checked

- **probe**: a script in `tests/canvas/` prints the result of each case.
  `tests/canvas-diff.sh` runs it in `ztk --headless` and compares the
  output with `NAME.out`, the output of `wish` 9.1.0 on X11 for the same
  script. `tests/canvas-diff.sh --oracle WISH` writes the `.out` files
  again. CI runs the probes on Linux.
- **pixels**: the probe `pixels` draws a scene for each item type, copies
  the canvas into a photo with `image` (Tk 9), and prints the runs of
  colors along a row or a column. The scans cross the straight edges,
  where `wish` and ztk both fill whole pixels.
- **unit**: a test in `src/tests/canvas.zig`.

A probe has no result that depends on the metrics of a font or on the
scaling of the screen (`-width 1c`), because these differ between two
programs on the same machine.

The state of a part is **equal** (each case gives the result of
`wish` 9.1), **differs** (`docs/differences.md` names the difference
and its reason), or **absent**.

### The oracle

Build Tcl and Tk 9.1.0 from the source releases of tcl-lang.org, with
`--disable-shared`, into a folder of your choice. Run `wish9.1` in a
headless Weston with Xwayland, with its own `XDG_RUNTIME_DIR`:

```sh
weston --backend=headless --renderer=pixman --xwayland --socket=probe &
DISPLAY=:N tests/canvas-diff.sh --oracle /path/to/bin/wish9.1
```

`N` is the display that Weston prints in its log.

### Release of Tcl

The ztk program runs a script on Tcl 9.1, and there the canvas gives the
values and the messages of Tk 9.1. With `ztk --tcl 8.6`, the canvas gives
those of Tk 8.6.16: the default color `black`, a polygon with a fill and
no outline, an integer `-underline`, `bad screen distance`, `doesn't
exist`, and the error of `raise` and `lower` for a second tag with no
item. The unit tests run on Tcl 8.6.

## The pictures

`tools/canvas-scenes.tcl` draws 37 scenes, one for each item type and
option. It writes a PNG of each scene: `wish` 9.1 through `image`, and
ztk through `ztk::snapshot`. `tools/canvas-pictures.py` counts the pixels
that differ by more than 64 in a channel. The scenes are 160 by 120
pixels. The counts of ztk#853, before and after the changes:

| Scene | main | now | Cause of the rest |
|---|---|---|---|
| rectangles of width 1, 2, 3, filled, stippled; bitmap; image | 0 | 0 | |
| rectangle at 20.5 | 400 | 0 | |
| line of width 1 and 3, across and down | 2 to 6 | 0 | |
| dashed line | 24 | 0 | |
| oval of width 1 | 293 | 140 | antialiased curve |
| oval of width 3 | 309 | 156 | antialiased curve |
| filled oval | 144 | 94 | antialiased curve |
| polygon with no `-outline` | 318 | 149 | antialiased slant; Tk 9 draws the outline |
| arc pieslice, chord | 150, 240 | 79, 124 | antialiased curve |
| arc of width 2 | 192 | 192 | X11 draws a wide arc with gaps |
| smooth line of width 2 | 316 | 316 | antialiased curve, and X11 puts an even stroke half a pixel down and right on a slant |
| text, turned text | 339, 381 | 339, 381 | the fonts differ |

## Widget options

| Part | State | Check |
|---|---|---|
| The standard options (`-background` to `-yscrollcommand`) | equal | probe `options` |
| `-closeenough`, `-confine`, `-height`, `-scrollregion`, `-state`, `-width`, `-xscrollincrement`, `-yscrollincrement` | equal | probe `options` |
| A new `-xscrollincrement` or `-yscrollincrement` puts the view on a multiple of the increment | equal (repaired in ztk#853) | probe `commands` |
| The form of a synonym in `configure`: `{-bd borderWidth}` | equal | probe `options` |

## Subcommands

| Subcommand | State | Check |
|---|---|---|
| `addtag` (above, all, below, closest, enclosed, overlapping, withtag) | equal | probe `commands` |
| `bbox` | equal: the box of an arc and of a polygon with a wide outline are repaired in ztk#853 | probe `commands` |
| `bind` | equal | probe `commands` |
| `canvasx`, `canvasy` | equal | probe `commands`, `values` |
| `cget`, `configure` | equal | probe `commands` |
| `coords` | equal: the corners of a rectangle, an oval, and an arc go in order (ztk#853) | probe `commands` |
| `create` | equal: a polygon of one or two points, and the message of a create with no coordinates (ztk#853) | probe `commands`, `values` |
| `dchars`, `insert`, `rchars`, `index`, `icursor` | equal (text, line, polygon) | probe `commands` |
| `delete`, `dtag`, `gettags`, `type` | equal | probe `commands` |
| `find` (the same searches as `addtag`) | equal: `enclosed` and `overlapping` test the shape of the item, and the distance of a text is to the text of each line (ztk#853) | probe `commands` |
| `focus` | equal | probe `commands` |
| `image` **9** | differs: a zoom above 64 is an error, and a missing photo has a message | probe `tk9`, unit |
| `imove` | equal | probe `commands` |
| `itemcget`, `itemconfigure` | equal | probe `commands`, `values` |
| `lower`, `raise` | equal: a second tag with no item moves nothing (ztk#853) | probe `commands` |
| `move`, `moveto` | equal | probe `commands` |
| `postscript` | differs: the options and the box are those of wish; the prolog and the drawing are ztk's own | unit |
| `rotate` **9** | equal | probe `tk9`, unit |
| `scale` | equal: a factor of 0 is an error (ztk#853) | probe `commands` |
| `scan` | equal | unit |
| `select` (adjust, clear, from, item, to) | equal | probe `commands` |
| `xview`, `yview` | equal: the message of a bad unit is that of Tk 9 (ztk#853) | probe `commands` |
| The list of subcommands in the message of a bad subcommand has `image` and `rotate` | equal (ztk#853) | probe `commands` |

## Tags, indices, and coordinates

| Part | State | Check |
|---|---|---|
| Tag expressions: `&&`, `\|\|`, `^`, `!`, parentheses | equal | probe `commands` |
| Indices: a number, `end`, `insert`, `sel.first`, `sel.last` | equal | probe `commands` |
| Index `@x,y` of a line or a polygon: the first nearest point | equal | probe `commands` |
| Index `@x,y` of a text | equal | unit (depends on the font) |
| Dash patterns (`-dash` as a list or as `.,-_`) | equal | probe `values`, `pixels` |
| A bad screen distance: `expected screen distance but got "x"` | equal (ztk#853) | probe `values`, `commands`, `tk9` |
| Units `c`, `i`, `m`, `p` | differs: ztk counts 96 pixels to the inch, and wish the dots of the X server | none |

## Item types and their options

| Item, option | State | Check |
|---|---|---|
| The default color of an item: `#000000` | equal (ztk#853) | probe `options` |
| polygon: no fill and a black outline by default (Tk 9) | equal (ztk#853) | probe `options`, `tk9`, `pixels` |
| text `-underline`: an index (`""`, `end`, `end-1`, `2+1`) (Tk 9) | equal (ztk#853) | probe `options`, `tk9` |
| `-width` of a text: a negative width is an error (Tk 9) | equal (ztk#853) | probe `values`, `tk9` |
| `-width`, `-activewidth`, `-disabledwidth` | equal | probe `values` |
| arc `-start`, text `-angle`: in [0, 360) | equal | probe `values`, `tk9` |
| arc `-extent`: the turns cut toward zero, so 360 is 0 | equal | probe `values` |
| arc `-height` **9**: the coordinates are a chord, and the item gets the box of the circle, `-start`, and `-extent` | equal (ztk#853) | probe `tk9` |
| line `-smooth`: `true`, `raw`, or `0` | equal | probe `values` |
| line, polygon `-splinesteps`: in [1, 100] | equal | probe `values` |
| line `-arrowshape`: the message of a bad shape names the value | equal (ztk#853) | probe `commands` |
| text `-angle`: the drawing, the box, the hit test, and `index @x,y` | equal | unit |
| `-stipple`, `-outlinestipple` and their active and disabled forms | equal | probe `values`, `pixels`, unit |
| `-offset`, `-outlineoffset` | equal | probe `values`, unit |
| bitmap items: the bitmaps of Tk | equal | probe `pixels`, unit |
| image items | equal | probe `pixels`, unit |
| window items: the box of a window before it has a size uses its requested size | equal (ztk#853) | probe `commands` |

## The drawing

| Part | State | Check |
|---|---|---|
| A rectangle, an oval, and an arc are on whole pixels: 20.5 draws at 21, as in Tk | equal (ztk#853) | probe `pixels` |
| A stroke of an odd width covers the pixels of wish: half a pixel in from the edge of the fill, for each item type (ztk#853: the outline of an oval and of an arc was half a pixel off its fill) | equal | probe `pixels` |
| The butt end of a line of an odd width ends on a pixel edge, and an arrowhead lies on the pixels of its line | equal (ztk#853) | probe `pixels` |
| Curves and slants | differs: ztk draws antialiased edges, and X11 draws aliased edges | pictures |

## The results of ztk#853

The 220 calls of the manual page in the comment of ztk#853, against
`wish` 9.1.0: main gave 194 equal and 27 different. Now 212 are equal.
The rest of the different results: two calls of units (`5c`, `1i`) and
two calls of `postscript` (above), one `rotate` where Tk gives
5.999999860769378 and ztk gives 6.0, and the `find` calls that depend on
the metrics of a font.

## The reference

The behavior of the canvas comes from Tk (tcl-lang.org) under its BSD
license: the manual page of Tk 9.1 and the output of `wish` 9.1.0 and
8.6.16. The code of ztk has no code of Tk.
