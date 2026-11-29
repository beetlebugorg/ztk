# Tin Moon 3: Wind, lift, and a drag

In this step the balloon flies: warm air lifts it, the wind of its layer pushes it, and the ground lands it or breaks it. Then a drag on the sky sets the heat. You learn a physics in one proc with no side effects, and a drag that sets a value.

## The flight is one proc

`fly` runs one frame of the flight ([the code](../../toys/tinmoon.tcl#L290-L352)). It changes only the state of the flight: the balloon `b`, the heat, the fuel, and a few counters. It draws no item and plays no sound. It gives back a list of events instead, such as `touch`, `mote`, `crash`, or `pad`, and `step` reacts to each one ([the code](../../toys/tinmoon.tcl#L264-L288)). So the bot of [step 4](bot.md) can run the same `fly` with no window.

## Warm air is slow

The burner does not lift the balloon at once. The air in the balloon, `b(temp)`, moves 2.5 percent of the way to the heat in each frame. The lift is the air above 0.42:

```tcl
set b(temp) [expr {$b(temp) + ($heat - $b(temp)) * 0.025}]
set lift [expr {($b(temp) - 0.42) * ("heavy" in $mods ? 0.075 : 0.09)}]
set b(vy) [expr {($b(vy) - $lift + 0.0) * 0.985}]
```

This lag is the game: you must turn the burner up before you need to rise, and down before you need to sink.

## Layers of wind

A level has one to three layers of wind, each `{top bottom speed}`. `wind` gives the speed at a height, and the balloon moves 3 percent of the way to that speed in each frame ([the code](../../toys/tinmoon.tcl#L140-L150)). To go left, find a layer whose wind goes left.

## A soft landing

At the ground, a slow touch lands and a fast one crashes ([the code](../../toys/tinmoon.tcl#L323-L340)). A crash is a speed down of more than 1.5 pixels a frame, a basket that swings too much, or a hit on the side of a spire. `groundY` gives the height of the ground at any x, from the points of the level with a straight line between them.

The snippet has two layers of wind, the warm air, the ground, and a pad. Drag up or down on the sky to set the heat. Land softly on the green pad.

![Two layers of wind, the balloon in the air, the green pad on the ground, and the text "Heat 0.40"](../../site/shots/widget-tm-fly-light.png)

<!-- widget: tm-fly; title: Wind, lift, and a drag; shot: set heat 0.75; time fly 240; set heat 0.4; time fly 60; .c itemconfigure msg -text "Heat 0.40"; after cancel tick; tick -->
```tcl
# Drag up or down on the sky to set the heat. Land softly on the green pad.
set VW 340; set VH 220
canvas .c -width $VW -height $VH -background #0d1726 -highlightthickness 0
pack .c
. configure -background #0d1726
# Two layers of wind {top bottom speed}: high to the right, low to the left.
set winds {{0 110 0.8} {110 220 -0.5}}
.c create line 0 110 $VW 110 -fill #243756 -dash {4 6}
.c create text 60 60 -text "▶" -fill #2f4770 -font {TkFixedFont 9 bold}
.c create text 60 160 -text "◀" -fill #2f4770 -font {TkFixedFont 9 bold}
.c create rectangle 0 200 $VW $VH -width 0 -fill #1b2333
.c create rectangle 250 196 320 200 -width 0 -fill #6fd3a8
.c create oval 0 0 1 1 -width 0 -fill #f2a541 -tags env
.c create rectangle 0 0 1 1 -width 0 -fill #8a5a2b -tags basket
.c create text 170 20 -fill #f1ead8 -font {TkFixedFont 10 bold} -tags msg
array set b {x 40 y 199 vx 0 vy 0 temp 0.3 landed 1}
set heat 0.3
proc wind {y} {
    foreach l $::winds { lassign $l top bot speed; if {$y >= $top && $y < $bot} { return $speed } }
    return 0.0
}
proc fly {} {
    global b heat
    # Warm air follows the burner with a lag.
    set b(temp) [expr {$b(temp) + ($heat - $b(temp)) * 0.025}]
    set lift [expr {($b(temp) - 0.42) * 0.09}]
    set b(vy) [expr {max(-1.6, min(2.2, ($b(vy) - $lift) * 0.985))}]
    # The wind of the layer moves the balloon, and its speed changes slowly.
    set ax [expr {$b(landed) ? -$b(vx) * 0.3 : ([wind $b(y)] - $b(vx)) * 0.03}]
    set b(vx) [expr {$b(vx) + $ax}]
    set b(x) [expr {max(14, min($::VW - 14, $b(x) + $b(vx)))}]
    set b(y) [expr {max(72, $b(y) + $b(vy))}]
    # The ground: a soft touch lands, a fast one crashes.
    if {$b(y) >= 199} {
        if {$b(vy) > 1.5} { return crash }
        set b(y) 199; set b(vy) 0; set b(landed) 1
        if {$b(x) > 254 && $b(x) < 316} { return pad }
    } elseif {$b(y) < 197} { set b(landed) 0 }
    return ""
}
proc tick {} {
    global b
    after 16 tick
    switch [fly] {
        crash { .c itemconfigure msg -text "Too fast"; array set b {x 40 y 199 vx 0 vy 0 temp 0.3 landed 1}; set ::heat 0.3 }
        pad { .c itemconfigure msg -text "Delivered" }
    }
    .c coords env [expr {$b(x) - 19}] [expr {$b(y) - 62}] [expr {$b(x) + 19}] [expr {$b(y) - 20}]
    .c coords basket [expr {$b(x) - 6}] [expr {$b(y) - 9}] [expr {$b(x) + 6}] [expr {$b(y) - 1}]
}
# A drag: 110 pixels go from no heat to full heat.
bind .c <ButtonPress-1> { set ptr [list %y $heat]; .c itemconfigure msg -text "" }
bind .c <B1-Motion> {
    lassign $ptr y0 h0
    set heat [expr {max(0.0, min(1.0, $h0 + ($y0 - %y) / 110.0))}]
    .c itemconfigure msg -text "Heat [format %.2f $heat]"
}
tick
```

## A drag sets the heat

On a phone, the scale is small for a finger. So a drag anywhere on the sky moves the burner: 110 pixels of drag go from no heat to full heat ([the code](../../toys/tinmoon.tcl#L455-L479)). The press keeps the place and the heat of its start, and each move sets the heat from the distance:

```tcl
set heat [expr {max(0.0, min(1.0, $ptr(heat) + ($ptr(y) - $y) / 110.0))}]
```

- The heat stays when the finger lifts, as a scale stays.
- A move of less than 8 pixels is no drag yet, so a tap stays a tap. A tap on the mark II at the top right pauses.
- `heat` is the variable of the scale, so the scale moves with the drag.

**Next:** [4. A bot proves each sky](bot.md).
