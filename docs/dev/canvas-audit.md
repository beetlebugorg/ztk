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

| Part | ztk | Check | Page |
|---|---|---|---|
| The standard options (`-background` to `-yscrollcommand`) | yes | probe `options` | [Options](../reference/canvas.tcl#options) |
| `-closeenough`, `-confine`, `-height`, `-scrollregion`, `-state`, `-width`, `-xscrollincrement`, `-yscrollincrement` | yes | probe `options` | [Options](../reference/canvas.tcl#-scrollregion) |
| The form of a synonym in `configure`: `{-bd borderWidth}` | repaired here (it gave `{-bd -borderwidth}`) | probe `options` | [Options](../reference/canvas.tcl#options) |

## Subcommands

| Subcommand | ztk | Check | Page |
|---|---|---|---|
| `addtag` (above, all, below, closest, enclosed, overlapping, withtag) | yes | probe `commands` | [`addtag`](../reference/canvas.tcl#subcommands) |
| `bbox` | yes | probe `commands` | [`bbox`](../reference/canvas.tcl#subcommands) |
| `bind` | yes | probe `commands` | [Bindings](../reference/canvas.tcl#bindings) |
| `canvasx`, `canvasy` | repaired here: the screen coordinate is a whole pixel, rounded away from zero, and the grid is the same on each side of zero | probe `commands`, `values` | [`canvasx`](../reference/canvas.tcl#subcommands) |
| `cget`, `configure` | yes | probe `commands` | [`configure`](../reference/canvas.tcl#subcommands) |
| `coords` | yes | probe `commands` | [`coords`](../reference/canvas.tcl#subcommands) |
| `create` | repaired here: a create that fails on its coordinates or options uses an id, as in Tk | probe `values` | [`create`](../reference/canvas.tcl#subcommands) |
| `dchars`, `insert`, `rchars`, `index`, `icursor` | yes (text, line, polygon) | probe `commands` | [`index`](../reference/canvas.tcl#subcommands) |
| `delete`, `dtag`, `gettags`, `type` | yes | probe `commands` | [`delete`](../reference/canvas.tcl#subcommands) |
| `find` (the same searches as `addtag`) | yes | probe `commands` | [`find`](../reference/canvas.tcl#subcommands) |
| `focus` | yes | probe `commands` | [`focus`](../reference/canvas.tcl#subcommands) |
| `image` **9** | yes: as wish 9.1.0, with any subsample and zoom: the size is the whole part of the size times the zoom over the subsample; the message for an image that does not exist differs (docs/differences.md) | unit, probe `tk9` | [`image`](../reference/canvas.tcl#subcommands) |
| `imove` | yes | probe `commands` | [`imove`](../reference/canvas.tcl#subcommands) |
| `itemcget`, `itemconfigure` | yes | probe `commands`, `values` | [`itemconfigure`](../reference/canvas.tcl#subcommands) |
| `lower`, `raise` | yes | probe `commands` | [`raise`](../reference/canvas.tcl#subcommands) |
| `move`, `moveto` | yes | probe `commands` | [`move`](../reference/canvas.tcl#subcommands) |
| `postscript` | yes: the options and the box from the manual page and runs of wish 8.6.16; the prolog and the drawing are ztk's own | unit | [`postscript`](../reference/canvas.tcl#subcommands) |
| `rotate` **9** | yes: as wish 9.1.0 | unit, probe `tk9` | [`rotate`](../reference/canvas.tcl#subcommands) |
| `scale` | yes | probe `commands` | [`scale`](../reference/canvas.tcl#subcommands) |
| `scan` | yes | unit | [`scan`](../reference/canvas.tcl#subcommands) |
| `select` (adjust, clear, from, item, to) | yes | probe `commands` | [`select`](../reference/canvas.tcl#subcommands) |
| `xview`, `yview` | yes | probe `commands` | [`xview`](../reference/canvas.tcl#subcommands) |

## Tags, indices, and coordinates

| Part | ztk | Check | Page |
|---|---|---|---|
| Tag expressions: `&&`, `\|\|`, `^`, `!`, parentheses | yes | probe `commands` | [Tag expressions](../reference/canvas.tcl#tag-expressions) |
| Indices: a number, `end`, `insert`, `sel.first`, `sel.last` | yes | probe `commands` | [Indices](../reference/canvas.tcl#indices) |
| Index `@x,y` of a line or a polygon: the first nearest point | repaired here (it gave an error) | probe `commands` | [Indices](../reference/canvas.tcl#indices) |
| Index `@x,y` of a text | yes | none (depends on the font) | [Indices](../reference/canvas.tcl#indices) |
| Dash patterns (`-dash` as a list or as `.,-_`) | yes | probe `values` | [Dash patterns](../reference/canvas.tcl#dash-patterns) |
| The error of a bad dash list names the bad number | repaired here (it gave the whole list) | probe `values` | [Dash patterns](../reference/canvas.tcl#dash-patterns) |

## Item types and their options

The list of options of each type and their defaults are the same as in
Tk 8.6.18 (probe `options`). The table lists what ztk does with each.

| Item, option | ztk | Check | Page |
|---|---|---|---|
| The default color of an item: `black` | repaired here (it gave `#000000`) | probe `options` | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| `-width`, `-activewidth`, `-disabledwidth`: a double, and an error for a negative width | repaired here (it gave the text as given, and 0 for a negative width) | probe `values` | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| arc `-start`, text `-angle`: in [0, 360) | repaired here | probe `values` | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| arc `-extent`: the turns cut toward zero, so 360 is 0 | repaired here (it kept the value in [-360, 360]) | probe `values` | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| line `-smooth`: `true`, `raw`, or `0` | repaired here | probe `values` | [Smooth methods](../reference/canvas.tcl#smooth-methods) |
| line, polygon `-splinesteps`: in [1, 100] | repaired here | probe `values` | [Smooth methods](../reference/canvas.tcl#smooth-methods) |
| arc `-height` **9** | yes: the chord is the points of the create or of the last `coords`, at create and at each later configure; a move or a scale does not change it, as in wish 9.1.0 | unit, probe `tk9` | [`create`](../reference/canvas.tcl#subcommands) |
| text `-angle`: the drawing, the box, the hit test, and `index @x,y` | yes: anticlockwise around the anchor, as in Tk 8.6.16; each glyph image is read under the turn, and the selection, the underline, and the cursor are turned boxes | unit | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| `-stipple`, `-outlinestipple` and their active and disabled forms: the check of the name | yes: a bitmap of Tk or an @file, as in Tk | probe `values` | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| The stipple of the fill and the outline of a rectangle, an oval, an arc, a polygon, and a line, after the state | yes: the pattern repeats from the origin of the canvas | unit | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| The stipple of a text item | yes: each run of kept pixels of a glyph is a quad with its part of the atlas, and the underline keeps the stipple | unit | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| `-offset`, `-outlineoffset`: the forms and the messages, and the text that `itemcget` gives | yes | probe `values` | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| `-offset x,y` and a side (`n`, `se`, ...) move the pattern | yes | none | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| `-offset #x,y` from the toplevel | yes: the origin is the point of the window | unit | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| bitmap items: the bitmaps of Tk (`error`, `gray50`, ...) | yes | unit | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |
| image, window items | yes | unit | [The options of each type](../reference/canvas.tcl#the-options-of-each-type) |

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
the options of each item type, and each row of this audit links to
its place on the page. The contact sheet of the lines of the canvas is
`docs/sheets/canvas.md`. `tests/canvas-pixels.sh` compares the pixels
of a scene of the item types and the line styles with wish 9.1.0: on
2026-12-20, on a Linux x86_64 cloud host with Xvfb, 1.62% of the
pixels differ by more than 64 in a channel, all on the edges, which
ztk smooths and Tk built with no Xft does not. The check fails above
2%.

## The reference

The behavior of the canvas comes from Tk (tcl-lang.org) under its BSD
license: the manual page of Tk 9.1 and the output of Tk 8.6.18. The
code of ztk has no code of Tk.
