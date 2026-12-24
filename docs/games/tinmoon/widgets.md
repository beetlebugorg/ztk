# Tin Moon 1: The burner and the fuel

In this step you build the controls of Tin Moon: a `ttk::scale` for the burner and a `ttk::progressbar` for the fuel, beside and under the canvas. You learn `-variable`, which links a widget to a global variable, and a layout with `grid`.

## A widget and the game share a variable

`-variable heat` links the scale to the global variable `heat`. A drag of the scale sets `heat`, and a new value of `heat` moves the scale. The game never talks to the scale: it reads and writes `heat`, and Tk keeps the two equal ([the code](../../toys/tinmoon.tcl#L60-L73)).

```tcl
ttk::scale .side.heat -orient vertical -from 1 -to 0 -variable heat -length 150
ttk::progressbar .fuel -orient horizontal -maximum 100 -variable fuel -length $VW
```

- `-from 1 -to 0` puts full heat at the top of a vertical scale.
- The progress bar shows `fuel` from 0 to `-maximum`. Each frame burns fuel by the heat, and the bar follows.

## The keys move the scale

The keys do not set the heat directly. Up and Down set `g(hold)` to 1 or -1, and each frame moves `heat` by 0.025 while a key is down ([the code](../../toys/tinmoon.tcl#L264-L267)). So a key moves the burner from no heat to full heat in 40 frames, and the scale moves with it. The snippet has the same rules. Drag the scale, or click the window and hold Up or Down.

![A balloon with a flame, the scale HEAT on the right with its orange knob near the top, and the green fuel bar under the canvas at about two thirds](../../site/shots/widget-tm-widgets-light.png)

<!-- widget: tm-widgets; title: The burner and the fuel; shot: set heat 0.8; set fuel 62; tick -->
```tcl
# Drag the scale, or click the window and hold Up or Down.
ztk::style add {
    TScale::trough { background-color: #22324d; }
    TScale::slider { background-color: #f2a541; }
    TProgressbar::trough { background-color: #22324d; }
    TProgressbar::bar { background-color: #6fd3a8; }
}
. configure -background #0d1726
canvas .c -width 270 -height 170 -background #0d1726 -highlightthickness 0
frame .side -background #0d1726
label .side.heatT -text HEAT -background #0d1726 -foreground #8fa3bf -font {TkFixedFont 8 bold}
# The scale and the game share the variable heat.
ttk::scale .side.heat -orient vertical -from 1 -to 0 -variable heat -length 150
ttk::progressbar .fuel -orient horizontal -maximum 100 -variable fuel -length 270
grid .c -row 0 -column 0 -padx {6 4} -pady {6 2}
grid .side -row 0 -column 1 -rowspan 2 -sticky ns -pady 6
grid .fuel -row 1 -column 0 -sticky ew -padx {6 4} -pady {0 6}
pack .side.heatT -pady {4 2}
pack .side.heat -fill y -expand 1
set heat 0.45; set fuel 100; set hold 0
# The balloon, and a flame that grows with the heat.
.c create oval 115 30 155 74 -width 0 -fill #f2a541
.c create rectangle 129 96 141 106 -width 0 -fill #8a5a2b
.c create oval 0 0 1 1 -width 0 -fill #ffcf5c -tags flame
proc tick {} {
    global heat fuel hold
    after 16 tick
    # A held key moves the scale 0.025 in each frame.
    if {$hold} { set heat [expr {max(0.0, min(1.0, $heat + $hold * 0.025))}] }
    if {$fuel <= 0} { set heat 0 }
    set fuel [expr {max(0, $fuel - $heat * 0.045)}]
    set fl [expr {$heat * 12}]
    .c coords flame 132 [expr {90 - $fl}] 138 92
}
bind . <KeyPress-Up> { set hold 1 }
bind . <KeyPress-Down> { set hold -1 }
bind . <KeyRelease-Up> { set hold 0 }
bind . <KeyRelease-Down> { set hold 0 }
tick
```

## A layout with grid

`grid` places widgets in rows and columns ([the code](../../toys/tinmoon.tcl#L66-L72)):

```tcl
grid .c -row 0 -column 0 -padx {6 4} -pady {6 2}
grid .side -row 0 -column 1 -rowspan 2 -sticky ns -pady 6
grid .fuel -row 1 -column 0 -sticky ew -padx {6 4} -pady {0 6}
```

- The canvas is at row 0, column 0, and the fuel bar is under it, at row 1.
- The side panel is in column 1 and spans both rows. `-sticky ns` stretches it from the top to the bottom.
- `-sticky ew` stretches the fuel bar to the width of the canvas.

Inside the side panel, `pack` stacks the label HEAT and the scale. One window can use `grid` in one container and `pack` in another.

## Styles for ttk widgets

The theme of ztk draws a ttk widget in parts, and `ztk::style add` colors each part ([the code](../../toys/tinmoon.tcl#L53-L58)). The scale has a trough and a slider, and the progress bar has a trough and a bar. The [Stylesheet reference](../../stylesheet.md) has the names of the parts.

![Tin Moon in flight: the balloon high in the sky, the moon, the streaks of the wind, the scale on the right, and the fuel bar](../../site/shots/game-tinmoon-play.png)

**Next:** [2. A world wider than the window](world.md).
