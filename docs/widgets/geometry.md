# pack, grid, and place

ztk has the three geometry managers of Tk, with all their subcommands and options. It also has `flex`, a fourth manager with the flexible box layout of CSS: see [Flex layout](../flex.md).

| Manager | Use it for |
|---|---|
| `pack` | A stack of widgets on the sides of a container, as in each Tk program. |
| `grid` | A form or a table: rows and columns that line up across the window. |
| `place` | A widget at a fixed position or at a fraction of its container. |
| [`flex`](../flex.md) | A toolbar, cards that wrap to the next line, or regions that grow and shrink. A stylesheet can give the layout with `display: flex`. |

**Live:** each example uses them. The [calculator](https://beetlebug.org/ztk/play/index.html?example=calculator) is one `grid`, and the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery) mixes `pack` and `grid`.

![A toolbar with New and Open, a form with Name and Email entries and a blue New badge on its corner, and the status line Ready at the bottom](../site/shots/widget-geometry-light.png)

<!-- widget: geometry; resize: 300x220-640x400; shot: update -->
```tcl
wm title . "Contact"
ztk::style add {
    Label.badge { background: var(--accent); color: var(--accent-fg); border-radius: 9px; padding: 1px 8px; font-size: 11px; }
}
# pack: a toolbar at the top, a status line at the bottom.
frame .bar
button .bar.new -text New
button .bar.open -text Open
pack .bar.new .bar.open -side left -padx {0 8}
pack .bar -side top -fill x -padx 16 -pady {16 8}
label .status -text "Ready" -anchor w
pack .status -side bottom -fill x -padx 16 -pady 8

# grid: a form with a column that grows.
frame .form
label .form.l1 -text Name
entry .form.e1
label .form.l2 -text Email
entry .form.e2
grid .form.l1 .form.e1 -sticky ew -padx 4 -pady 4
grid .form.l2 .form.e2 -sticky ew -padx 4 -pady 4
grid columnconfigure .form 1 -weight 1
grid configure .form.l1 .form.l2 -sticky e
pack .form -fill both -expand 1 -padx 12

# place: a badge in the corner of the form.
label .badge -text New
ztk::class .badge add badge
place .badge -in .form -relx 1.0 -x 4 -y -6 -anchor ne
```

Drag the grip in the corner of the window, or use Narrow and Wide: the entries of the grid grow with the window, the status line stays at the bottom, and the badge stays at the corner of the form.

A comparison tool runs random layouts in ztk and in `wish` 8.6.16. `pack` and `place` gave the same result in each run. `grid` differs by one pixel in a few rare layouts with overlapping spans. A distance with a unit (`1c`) uses 96 / 72 pixels in a point.
