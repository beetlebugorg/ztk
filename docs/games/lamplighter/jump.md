# Lamplighter 3: Run and jump

In this step the hero runs, jumps, and lands on the blocks of a street. You learn a game loop with speed and gravity, collisions with blocks from a list, and two small rules that make a jump feel fair: the jump buffer and coyote time.

## A street is data

Each street of a level is a list: its name, then its blocks, ledges, lamps, springs, boats, boards that break, and water ([the code](../../toys/lamplighter.tcl#L54-L83)). A block is `{x0 top x1}` and goes down to the floor. A ledge is a thin floor that you can jump up through.

```tcl
{Granary {{0 196 120} {120 150 240} {240 196 472}} {} {{180 120} {360 166}} {} {} {} {}}
```

The proc `street` draws these parts, and the proc `step` reads the same lists for the physics. So the picture and the rules always agree.

## Speed and gravity

The hero has a place `h(x)`, `h(y)` and a speed `h(vx)`, `h(vy)` in pixels a frame. Each frame of `step` ([the code](../../toys/lamplighter.tcl#L399-L524)):

1. A held arrow adds 0.45 to the speed, up to 2.7. With no arrow, the hero slows down. In the air both are smaller, so a jump keeps its way.
2. Gravity adds to the speed down: 0.30 on the way up while you hold the jump key, else 0.42. A short press gives a low jump, and a long press a high one.
3. The hero moves by its speed. A block in the way stops it at the side of the block.
4. A fall onto a floor from above lands: the hero stands on the top, and `h(ground)` is 1.

The snippet has the same rules, with an auto walk as the game has on a phone. Click, tap, or press Space to jump.

![A street of three blocks with a gap and a high step, and the hero in the air over the gap](../../site/shots/widget-ll-jump-light.png)

<!-- widget: ll-jump; title: Run and jump; shot: time step 20; jump; time step 14 -->
```tcl
# The hero walks by itself and waits at a wall.
# Click, tap, or press Space to jump.
set W 340; set H 220
# The blocks of the street: {x0 top x1}, each down to the floor.
set blocks {{0 180 110} {150 180 230} {230 140 340}}
canvas .c -width $W -height $H -background #24204a -highlightthickness 0
pack .c
. configure -background #24204a
foreach b $blocks {
    lassign $b x0 y x1
    .c create rectangle $x0 $y $x1 $H -width 0 -fill #241b36
    .c create rectangle $x0 $y $x1 [expr {$y + 3}] -width 0 -fill #6f5a8f
}
.c create rectangle $W $H [expr {$W + 1}] [expr {$H + 1}] -width 0 -fill #4a86a8 -tags hero
array set h {x 20 y 173 vx 0 vy 0 ground 1 coyote 0 buffer 0 face 1}
proc jump {} { set ::h(buffer) 7 }
proc step {} {
    global h blocks W H
    # Walk: speed up to 2.7 pixels a frame. A wall stops the hero.
    set h(vx) [expr {max(-2.7, min(2.7, $h(vx) + $h(face) * 0.45))}]
    # A jump waits 7 frames for the ground (the buffer), and the ground
    # stays 6 frames after an edge (coyote time).
    if {$h(buffer) > 0} { incr h(buffer) -1 }
    if {$h(ground)} { set h(coyote) 6 } elseif {$h(coyote) > 0} { incr h(coyote) -1 }
    if {$h(buffer) > 0 && $h(coyote) > 0} { set h(vy) -6.3; set h(buffer) 0; set h(coyote) 0; set h(ground) 0 }
    # Gravity: less on the way up.
    set h(vy) [expr {min(6.0, $h(vy) + ($h(vy) < 0 ? 0.30 : 0.42))}]
    set h(x) [expr {$h(x) + $h(vx)}]
    foreach b $blocks {
        lassign $b x0 top x1
        if {$h(y) + 7 > $top + 2 && $h(x) + 5 > $x0 && $h(x) - 5 < $x1} {
            set h(x) [expr {$h(vx) > 0 ? $x0 - 5 : $x1 + 5}]; set h(vx) 0
        }
    }
    if {$h(x) < 5 || $h(x) > $W - 5} { set h(face) [expr {$h(x) < 5 ? 1 : -1}] }
    set oy $h(y)
    set h(y) [expr {$h(y) + $h(vy)}]
    set h(ground) 0
    if {$h(vy) >= 0} {
        foreach b $blocks {
            lassign $b x0 top x1
            if {$oy + 7 <= $top + 1 && $h(y) + 7 >= $top && $h(x) + 4 > $x0 && $h(x) - 4 < $x1} {
                set h(y) [expr {$top - 7}]; set h(vy) 0; set h(ground) 1; break
            }
        }
    }
    # A fall into the gap: back to the start.
    if {$h(y) > $H + 10} { array set h {x 20 y 173 vx 0 vy 0 face 1} }
    .c coords hero [expr {$h(x) - 6}] [expr {$h(y) - 12}] [expr {$h(x) + 6}] [expr {$h(y) + 7}]
}
proc tick {} { after 16 tick; step }
bind .c <ButtonPress-1> jump
bind . <KeyPress-space> jump
tick
```

Change -6.3 to -4, and the jump is too low for the high step.

## The jump buffer and coyote time

A player presses the jump key a little before the hero lands, or a little after the hero walks off an edge. Two counters accept these presses ([the code](../../toys/lamplighter.tcl#L423-L431)):

```tcl
if {$h(buffer) > 0} { incr h(buffer) -1 }
if {$h(ground)} { set h(coyote) 6 } elseif {$h(coyote) > 0} { incr h(coyote) -1 }
if {$h(buffer) > 0 && $h(coyote) > 0} {
    set h(vy) -6.3; set h(buffer) 0; set h(coyote) 0; set h(ground) 0; set h(ride) -1
```

- A press sets `h(buffer)` to 7. The jump happens in the next 7 frames when the hero touches the ground.
- `h(coyote)` is 6 on the ground and counts down in the air. For 6 frames after an edge, a jump still works.

Both rules are invisible, and without them the game feels as if it drops presses.

## Squash and stretch

A jump stretches the hero: `h(sx)` 0.7 and `h(sy)` 1.35. A hard landing squashes it the other way. `draw` moves both values 25 percent back to 1 in each frame ([the code](../../toys/lamplighter.tcl#L553-L576)). The hero is six items: a cloak, a face, a hat, a pole, and the flame in two parts. `draw` gives each one new coordinates from the place and the two scales.

## One tap on a phone

On a touch screen, `toy(touch)` is 1, and a level starts in the auto mode. The hero walks by itself, turns back at the closed gate and at the left edge, and waits at a wall. A tap anywhere jumps, always the full height ([the code](../../toys/lamplighter.tcl#L402-L404)). The player needs one finger and no buttons. A press of Left or Right gives the walk back to the keys.

![Lamplighter on a phone in landscape: the street Ember Roofs 1 in the rain fills the screen, with the mark of the pause at the top right](../../site/shots/game-lamplighter-phone.png)

**Next:** [4. The endless street](run.md).
