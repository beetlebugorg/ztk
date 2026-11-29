# Lamplighter 4: The endless street

In this step the street has no end. A generator adds a piece ahead of the view, the view scrolls with the hero, and a piece that leaves the view goes away. You learn a camera with one `move` on a tag, items that go with their piece, and a generator that proves each piece with the physics of the game.

## A camera is one move

The canvas has no camera of its own. The game keeps the left edge of the view in `g(cam)` and gives each item of the street the tag `w`. When the camera moves, one command moves each item of the world the other way ([the code](../../toys/lamplighter.tcl#L1176-L1179)):

```tcl
set g(cam) [expr {$h(x) - 140}]
$c move w [expr {$run(shift) - $g(cam)}] 0
set run(shift) $g(cam)
```

The hero, the bar of the night, and the score have no tag `w`, so they stay in place. The hero stays 140 pixels from the left edge.

## Pieces come and go

A piece is a part of the street: flat ground, a lamp, a high lamp, a gap of water, a step up or down, or a board that breaks. Each item of piece `n` has the tag `pc$n` too. Each frame adds pieces while the street ends less than 200 pixels past the view, and deletes the pieces that are 40 pixels behind it ([the code](../../toys/lamplighter.tcl#L1180-L1186)):

```tcl
while {$run(genX) < $g(cam) + $W + 200} genPiece
while {[llength $run(pieces)] && [lindex $run(pieces) 0 1] < $g(cam) - 40} {
    set n [lindex $run(pieces) 0 3]
    $c delete pc$n
    set run(pieces) [lrange $run(pieces) 1 end]
}
```

So the count of items stays about the same over a long run. The snippet shows the count at the top. Click, tap, or press Space to jump the gaps.

![An endless street: the hero in the air, a gap of water ahead, and the text "35 m 11 items" at the top](../../site/shots/widget-ll-run-light.png)

<!-- widget: ll-run; title: The endless street; shot: time step 150; jump; time step 10 -->
```tcl
# An endless street: click, tap, or press Space to jump the gaps.
set W 340; set H 220
canvas .c -width $W -height $H -background #24204a -highlightthickness 0
pack .c
. configure -background #24204a
.c create text 8 6 -anchor nw -fill #f6ecd6 -font {TkFixedFont 10 bold} -tags hud
.c create rectangle 0 0 1 1 -width 0 -fill #4a86a8 -tags hero
# A random stream of its own, from a seed.
set rs 7
proc rnd {} { set ::rs [expr {($::rs * 1103515245 + 12345) % 2147483648}]; expr {$::rs / 2147483648.0} }
# The street: floors {x0 top x1}, and the pieces {x0 x1 n}.
set floors {}; set pieces {}; set genX 0; set count 0; set cam 0
# A piece: flat ground, or a gap of water. Its items have the tags w
# (they move with the camera) and pc$n (they go with the piece).
proc genPiece {} {
    global genX count floors pieces cam H
    set x $genX; set n [incr count]
    set t [list w pc$n]
    if {$n > 2 && [rnd] < 0.5} {
        set gap [expr {24 + int([rnd] * 40)}]
        lappend floors [list $x 196 [expr {$x + 60}]] [list [expr {$x + 60 + $gap}] 196 [expr {$x + 150 + $gap}]]
        .c create rectangle [expr {$x + 60 - $cam}] 206 [expr {$x + 60 + $gap - $cam}] $H -width 0 -fill #2b3f74 -tags $t
        set len [expr {150 + $gap}]
    } else {
        set len [expr {150 + int([rnd] * 80)}]
        lappend floors [list $x 196 [expr {$x + $len}]]
    }
    foreach f [lrange $floors end-1 end] {
        lassign $f a top b
        if {$a < $x} continue
        .c create rectangle [expr {$a - $cam}] $top [expr {$b - $cam}] $H -width 0 -fill #241b36 -tags $t
        .c create rectangle [expr {$a - $cam}] $top [expr {$b - $cam}] [expr {$top + 3}] -width 0 -fill #6f5a8f -tags $t
    }
    lappend pieces [list $x [expr {$x + $len}] $n]
    set genX [expr {$x + $len}]
}
array set h {x 30 y 189 vy 0 ground 1 coyote 0 buffer 0}
proc step {} {
    global h floors pieces genX cam W H
    if {$h(buffer) > 0} { incr h(buffer) -1 }
    if {$h(ground)} { set h(coyote) 6 } elseif {$h(coyote) > 0} { incr h(coyote) -1 }
    if {$h(buffer) > 0 && $h(coyote) > 0} { set h(vy) -6.3; set h(buffer) 0; set h(coyote) 0 }
    set h(vy) [expr {min(6.0, $h(vy) + ($h(vy) < 0 ? 0.30 : 0.42))}]
    set h(x) [expr {$h(x) + 2.0}]
    set oy $h(y); set h(y) [expr {$h(y) + $h(vy)}]; set h(ground) 0
    foreach f $floors {
        lassign $f x0 top x1
        if {$h(vy) >= 0 && $oy + 7 <= $top + 1 && $h(y) + 7 >= $top && $h(x) + 4 > $x0 && $h(x) - 4 < $x1} {
            set h(y) [expr {$top - 7}]; set h(vy) 0; set h(ground) 1; break
        }
    }
    # A fall into the water ends a run of the game. Here the hero comes back.
    if {$h(y) > $H + 10} { array set h {y 100 vy 0}; set h(x) [expr {$h(x) + 60}] }
    # The camera keeps the hero 100 pixels from the left: one move of the tag w.
    set new [expr {$h(x) - 100}]
    .c move w [expr {$cam - $new}] 0
    set cam $new
    # New pieces ahead of the view, and the pieces behind it go.
    while {$genX < $cam + $W + 100} genPiece
    while {[lindex $pieces 0 1] < $cam - 20} {
        .c delete pc[lindex $pieces 0 2]
        set pieces [lrange $pieces 1 end]
    }
    set floors [lmap f $floors { if {[lindex $f 2] < $cam - 20} continue; set f }]
    .c coords hero [expr {$h(x) - $cam - 6}] [expr {$h(y) - 12}] [expr {$h(x) - $cam + 6}] [expr {$h(y) + 7}]
    .c itemconfigure hud -text "[expr {int($h(x) / 10)}] m   [llength [.c find all]] items"
}
proc tick {} { after 16 tick; step }
proc jump {} { set ::h(buffer) 7 }
bind .c <ButtonPress-1> jump
bind . <KeyPress-space> jump
tick
```

## A seed for the street

The generator has its own random stream, from `run(seed)`, as in [Skate Pond 6](../skatepond/levels.md). The same seed gives the same street on each platform. The end of a run shows its seed, and `set ::toy(seed) N` before a run picks one.

## Prove each piece with the physics

A random gap can be too wide for a jump at the speed of the run. Before the generator keeps a piece, it runs the physics of the game over it ([the code](../../toys/lamplighter.tcl#L837-L939)):

1. `physics` is one frame of the run: the jump, gravity, the walls, the floors, and the boards. The run itself calls it for each frame too, so the test and the game use the same rules.
2. `trial` walks the hero over the piece, with a tap in its first frame or with no tap. It says 1 when the hero stands past the hazard in time.
3. `tapSpan` tries a tap at each frame of the way to the hazard, and finds the longest span of frames where a tap passes.

A piece passes when the walk passes with no tap, or when a span of at least 8 frames (133 milliseconds) passes. So a tap never needs perfect timing. A piece that fails gets easier, and the generator tries again ([the code](../../toys/lamplighter.tcl#L1012-L1030)).

![A street of the generator: rain over the roofs of a town at nightfall, the hero on the street, and the count of lamps and meters](../../site/shots/game-lamplighter-street.png)

## Streets with a gate

The levels after the five made by hand are streets of the same generator: a seed, a length in pieces, a style (a mix of pieces), modifiers, and a theme. After the last piece comes a gate, and the street ends there ([the code](../../toys/lamplighter.tcl#L1249-L1297)).

![The picker of Lamplighter: ten cards with a picture of each theme, stars under the first levels, and the selected street "6. Harbor Lanes 1"](../../site/shots/game-lamplighter-picker.png)

**Next:** [5. Make it yours](yours.md).
