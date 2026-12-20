# The canvas against the manual of Tk 9.1

ztk#853: the canvas of ztk implements each part of the manual page of
the canvas of Tk 9.1 (`doc/canvas.n` of tk9.1.0). This page lists each
part with its state in ztk, and the check of it.

## How a part is checked

- **probe**: a script in `tests/canvas/` prints the result of each case.
  `tests/canvas-diff.sh` runs it in `ztk --headless` and compares the
  output with `NAME.out`, the output of Tk 8.6.18 for the same script
  (`tests/canvas-diff.sh --oracle TCLSH` writes the `.out` files again).
  The probe `tk9` runs with `--tcl 9.1` against Tk 9.1.0:
  `tools/build-tk9.sh PREFIX` builds it, and
  `xvfb-run -a tests/canvas-diff.sh --oracle9 PREFIX/bin/wish9.1` writes
  `tk9.out` again.
  CI runs it on Linux.
- **unit**: a test in `src/tests/canvas.zig`.
- **none**: no check yet.

A probe has no result that depends on the metrics of a font or on the
scaling of the screen (`-width 1c`), because these differ between two
programs on the same machine. Tk on Windows gives `SystemButtonText`
as the default color of an item, and Tk on X11 gives `black`: the probe
`options.tcl` maps the first to the second.

Tk 9.1 is the reference of the manual. The probes run against Tk 8.6.18
for the parts that Tk 8.6 and Tk 9 share. The parts of Tk 9 only
(marked **9**) run in the probe `tk9` against Tk 9.1.0.

## Widget options

| Part | ztk | Check |
|---|---|---|
| The standard options (`-background` to `-yscrollcommand`) | yes | probe `options` |
| `-closeenough`, `-confine`, `-height`, `-scrollregion`, `-state`, `-width`, `-xscrollincrement`, `-yscrollincrement` | yes | probe `options` |
| The form of a synonym in `configure`: `{-bd borderWidth}` | repaired here (it gave `{-bd -borderwidth}`) | probe `options` |

## Subcommands

| Subcommand | ztk | Check |
|---|---|---|
| `addtag` (above, all, below, closest, enclosed, overlapping, withtag) | yes | probe `commands` |
| `bbox` | yes | probe `commands` |
| `bind` | yes | probe `commands` |
| `canvasx`, `canvasy` | repaired here: the screen coordinate is a whole pixel, rounded away from zero, and the grid is the same on each side of zero | probe `commands`, `values` |
| `cget`, `configure` | yes | probe `commands` |
| `coords` | yes | probe `commands` |
| `create` | repaired here: a create that fails on its coordinates or options uses an id, as in Tk | probe `values` |
| `dchars`, `insert`, `rchars`, `index`, `icursor` | yes (text, line, polygon) | probe `commands` |
| `delete`, `dtag`, `gettags`, `type` | yes | probe `commands` |
| `find` (the same searches as `addtag`) | yes | probe `commands` |
| `focus` | yes | probe `commands` |
| `image` **9** | yes: as wish 9.1.0, with any subsample and zoom: the size is the whole part of the size times the zoom over the subsample; the message for an image that does not exist differs (docs/differences.md) | unit, probe `tk9` |
| `imove` | yes | probe `commands` |
| `itemcget`, `itemconfigure` | yes | probe `commands`, `values` |
| `lower`, `raise` | yes | probe `commands` |
| `move`, `moveto` | yes | probe `commands` |
| `postscript` | yes: the options and the box from the manual page and runs of wish 8.6.16; the prolog and the drawing are ztk's own | unit |
| `rotate` **9** | yes: as wish 9.1.0 | unit, probe `tk9` |
| `scale` | yes | probe `commands` |
| `scan` | yes | unit |
| `select` (adjust, clear, from, item, to) | yes | probe `commands` |
| `xview`, `yview` | yes | probe `commands` |

## Tags, indices, and coordinates

| Part | ztk | Check |
|---|---|---|
| Tag expressions: `&&`, `\|\|`, `^`, `!`, parentheses | yes | probe `commands` |
| Indices: a number, `end`, `insert`, `sel.first`, `sel.last` | yes | probe `commands` |
| Index `@x,y` of a line or a polygon: the first nearest point | repaired here (it gave an error) | probe `commands` |
| Index `@x,y` of a text | yes | none (depends on the font) |
| Dash patterns (`-dash` as a list or as `.,-_`) | yes | probe `values` |
| The error of a bad dash list names the bad number | repaired here (it gave the whole list) | probe `values` |

## Item types and their options

The list of options of each type and their defaults are the same as in
Tk 8.6.18 (probe `options`). The table lists what ztk does with each.

| Item, option | ztk | Check |
|---|---|---|
| The default color of an item: `black` | repaired here (it gave `#000000`) | probe `options` |
| `-width`, `-activewidth`, `-disabledwidth`: a double, and an error for a negative width | repaired here (it gave the text as given, and 0 for a negative width) | probe `values` |
| arc `-start`, text `-angle`: in [0, 360) | repaired here | probe `values` |
| arc `-extent`: the turns cut toward zero, so 360 is 0 | repaired here (it kept the value in [-360, 360]) | probe `values` |
| line `-smooth`: `true`, `raw`, or `0` | repaired here | probe `values` |
| line, polygon `-splinesteps`: in [1, 100] | repaired here | probe `values` |
| arc `-height` **9** | yes: the chord is the points of the create or of the last `coords`, at create and at each later configure; a move or a scale does not change it, as in wish 9.1.0 | unit, probe `tk9` |
| text `-angle`: the drawing, the box, the hit test, and `index @x,y` | yes: anticlockwise around the anchor, as in Tk 8.6.16; each glyph image is read under the turn, and the selection, the underline, and the cursor are turned boxes | unit |
| `-stipple`, `-outlinestipple` and their active and disabled forms: the check of the name | yes: a bitmap of Tk or an @file, as in Tk | probe `values` |
| The stipple of the fill and the outline of a rectangle, an oval, an arc, a polygon, and a line, after the state | yes: the pattern repeats from the origin of the canvas | unit |
| The stipple of a text item | yes: each run of kept pixels of a glyph is a quad with its part of the atlas, and the underline keeps the stipple | unit |
| `-offset`, `-outlineoffset`: the forms and the messages, and the text that `itemcget` gives | yes | probe `values` |
| `-offset x,y` and a side (`n`, `se`, ...) move the pattern | yes | none |
| `-offset #x,y` from the toplevel | yes: the origin is the point of the window | unit |
| bitmap items: the bitmaps of Tk (`error`, `gray50`, ...) | yes | unit |
| image, window items | yes | unit |

## Next

The error codes of the canvas subcommands and of the item options are
as wish 8.6 and wish 9.1 (probes `errcode` and `tk9-errcode`). Still
open: the codes of the widget options `-confine`, `-width`, and
`-state` of the canvas, and of `scan mark` and `postscript -rotate`
(Tk 8.6); `bind` of an unknown event, which Tk takes with no error; and
the message of `addtag` with no tag.

The reference page (`docs/reference/canvas.tcl`) has the sections of
the manual page of Tk: the distances, the tag expressions, the display
list, the indices, the dash patterns, the arrows, the cap and join
styles, the smooth methods, the states, the bindings, and a table of
the options of each item type. ztk#1453 has the parts that are still
open: a link from each row of this audit to its place on the page, the
contact sheet, and a picture compare with wish.

## The reference

The behavior of the canvas comes from Tk (tcl-lang.org) under its BSD
license: the manual page of Tk 9.1 and the output of Tk 8.6.18. The
code of ztk has no code of Tk.
