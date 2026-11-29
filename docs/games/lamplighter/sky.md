# Lamplighter 2: Paint the night

In this step you paint a sky that turns from dusk to night, and a lamp that glows. You learn to mix colors in code, to change many items at once with `itemconfigure` on a tag, and to put items in the right order.

## Two palettes and a mix

The game has two palettes of eight colors: `dusk` and `night` ([the code](../../toys/lamplighter.tcl#L40-L52)). The dark of the level, `g(dark)`, goes from 0 to 1. Each color of the frame is a mix of its dusk color and its night color. `mix` mixes two colors by a fraction, one channel at a time:

```tcl
proc mix {a b t} {
    scan $a #%2x%2x%2x r1 g1 b1
    scan $b #%2x%2x%2x r2 g2 b2
    set t [expr {max(0.0, min(1.0, $t))}]
    format #%02x%02x%02x [expr {int($r1 + ($r2 - $r1) * $t)}] [expr {int($g1 + ($g2 - $g1) * $t)}] [expr {int($b1 + ($b2 - $b1) * $t)}]
}
```

`scan` reads the three channels of a color such as `#e0885e`, and `format` writes the mixed color back.

## Paint by tag

The sky is 20 bands, each a rectangle with the tags `sky` and `sky$k`. The hills, the ground, and the stars have a tag each. `paint` gives each tag its color for the dark of the frame with one `itemconfigure` ([the code](../../toys/lamplighter.tcl#L268-L286)). The canvas keeps the items, and only their colors change.

- Each band is a mix of the four sky colors of the palette, from the top to the horizon, so the sky has a gradient.
- `ease` bends the dark: the light goes slowly at first, fast in the middle, and slowly at the end.
- The stars start in the color of the sky, so you cannot see them. They come out as the night falls.

Night falls in the snippet in 10 seconds. Click the street to light the lamp and push the night back.

![A street at nightfall: a sky from dark blue to purple, stars, a hill, and a lit lamp with rings of gold glow](../../site/shots/widget-ll-sky-light.png)

<!-- widget: ll-sky; title: Paint the night; shot: set dark 0.8; light; paint $dark -->
```tcl
# Night falls in 10 seconds. Click the street to light the lamp.
set W 340; set H 220
array set dusk {sky0 #24204a sky1 #4a3366 sky2 #9a4f6e sky3 #e0885e hill #3a2c52 ground #241b36}
array set night {sky0 #080a1c sky1 #10142e sky2 #1a1d3e sky3 #262650 hill #141530 ground #0c0b1a}
proc mix {a b t} {
    scan $a #%2x%2x%2x r1 g1 b1
    scan $b #%2x%2x%2x r2 g2 b2
    set t [expr {max(0.0, min(1.0, $t))}]
    format #%02x%02x%02x [expr {int($r1 + ($r2 - $r1) * $t)}] [expr {int($g1 + ($g2 - $g1) * $t)}] [expr {int($b1 + ($b2 - $b1) * $t)}]
}
proc ease {t} { expr {$t < 0.5 ? 4 * $t * $t * $t : 1 - pow(-2 * $t + 2, 3) / 2} }
canvas .c -width $W -height $H -highlightthickness 0
pack .c
. configure -background #080a1c
# Twenty bands of sky, stars, a hill, and the ground.
for {set k 0} {$k < 20} {incr k} { .c create rectangle 0 [expr {$k * 9}] $W [expr {($k + 1) * 9}] -width 0 -tags "sky sky$k" }
for {set k 0} {$k < 20} {incr k} {
    set x [expr {($k * 131) % $W}]; set y [expr {($k * 37) % 50}]
    .c create rectangle $x $y [expr {$x + 2}] [expr {$y + 2}] -width 0 -tags star
}
set pts {}; for {set x 0} {$x <= $W + 40} {incr x 40} { lappend pts $x [expr {150 + 18 * sin($x / 70.0)}] }
.c create polygon 0 $H {*}$pts $W $H -width 0 -tags hill
.c create rectangle 0 180 $W $H -width 0 -tags ground
# The lamp: six rings of glow, hidden until the lamp is lit, a post, and the glass.
set lx 170; set ly 140
foreach r {40 33 27 21 15 10} k {6 5 4 3 2 1} {
    .c create oval [expr {$lx - $r}] [expr {$ly - $r}] [expr {$lx + $r}] [expr {$ly + $r}] -width 0 -state hidden -tags "glow g$k"
}
.c create rectangle [expr {$lx - 1}] [expr {$ly + 6}] [expr {$lx + 1}] 180 -width 0 -fill #1a1426
.c create polygon [expr {$lx - 6}] [expr {$ly - 4}] [expr {$lx + 6}] [expr {$ly - 4}] [expr {$lx + 4}] [expr {$ly + 6}] \
    [expr {$lx - 4}] [expr {$ly + 6}] -fill #4c4466 -outline #1a1426 -tags lamp
# The colors of the frame for the dark d, from 0 (dusk) to 1 (night).
proc paint {d} {
    global dusk night
    set t [ease $d]
    for {set k 0} {$k < 20} {incr k} {
        set u [expr {$k / 19.0 * 3}]; set a [expr {min(2, int($u))}]; set f [expr {$u - $a}]
        set top [mix $dusk(sky$a) $dusk(sky[expr {$a + 1}]) $f]
        set low [mix $night(sky$a) $night(sky[expr {$a + 1}]) $f]
        .c itemconfigure sky$k -fill [mix $top $low $t]
    }
    foreach k {hill ground} { .c itemconfigure $k -fill [mix $dusk($k) $night($k) $t] }
    .c itemconfigure star -fill [mix [mix $dusk(sky0) $night(sky0) $t] #dcd6ff [expr {($t - 0.3) * 1.6}]]
    set sky [mix $dusk(sky1) $night(sky1) $t]
    foreach k {6 5 4 3 2 1} f {0.07 0.13 0.2 0.29 0.4 0.56} { .c itemconfigure g$k -fill [mix $sky #ffd27a $f] }
}
set dark 0.0
proc tick {} {
    after 16 tick
    set ::dark [expr {min(1.0, $::dark + 1.0 / 600)}]
    paint $::dark
}
# A lit lamp shows its glow and pushes the night back.
proc light {} {
    .c itemconfigure lamp -fill #ffd27a
    .c itemconfigure glow -state normal
    set ::dark [expr {max(0.0, $::dark - 0.22)}]
}
bind .c <ButtonPress-1> light
tick
```

## A glow from six rings

A canvas has no blur. The glow of a lamp is six ovals, from large to small ([the code](../../toys/lamplighter.tcl#L206-L212)). Each ring mixes a little more gold into the sky behind it: 7 percent for the outer ring and 56 percent for the inner one. Six flat rings look like a soft light. `paint` mixes the rings again for each dark, so the glow always fits the sky.

## The order of items

A new item goes on top of the items before it. The glow must be over the windows of the houses and under the post of the lamp. When a lamp lights, the game moves its glow to that place in the order ([the code](../../toys/lamplighter.tcl#L488-L500)):

```tcl
$c itemconfigure lamp$k -fill #ffd27a
$c itemconfigure glow$k -state normal
$c raise glow$k window
$c lower glow$k post
```

`raise A B` puts the items of A just above the items of B. `lower A B` puts them just under.

## The night is a clock

Each frame adds 1/6,000 to `g(dark)`: about 100 seconds at 60 frames a second ([the code](../../toys/lamplighter.tcl#L406-L412)). Each lamp lowers it by 0.22. At 1 the night falls and the level ends. The bar at the top right shows the light that is left.

![The Ford at night: a dark sky with stars, the bar of the night almost empty and red, and the river under a boat](../../site/shots/game-lamplighter-night.png)

**Next:** [3. Run and jump](jump.md).
