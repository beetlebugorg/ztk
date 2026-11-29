# Tin Moon 2: A world wider than the window

In this step the sky is wider than the canvas, and the view follows the balloon. You learn the scroll region of a canvas, `xview moveto`, a camera that eases, and parallax: far things that move slower than near things.

## The canvas scrolls by itself

A canvas can show a part of a larger area. `-scrollregion` gives the size of the area, and `xview moveto F` puts the left edge of the view at the fraction F of its width ([the code](../../toys/tinmoon.tcl#L152-L156)). The items keep the coordinates of the world: a pad at x 1,100 stays at 1,100, and the canvas shows it when the view is there.

```tcl
.c configure -scrollregion [list 0 0 $W $VH]
```

[Lamplighter 4](../lamplighter/run.md) moves each item for its camera. Tin Moon lets the canvas do it: each level has a fixed width, so one scroll region holds it.

## A camera that eases

Each frame, the camera goes 8 percent of the way to the place that it wants ([the code](../../toys/tinmoon.tcl#L283-L286)). That place puts the balloon in the middle of the view, a little ahead in the way that it moves. So the view starts and stops smoothly.

```tcl
set want [expr {max(0, min($W - $VW, $b(x) - $VW / 2 + $b(vx) * 40))}]
set g(cam) [expr {$g(cam) + ($want - $g(cam)) * 0.08}]
```

`draw` then scrolls the canvas to the camera ([the code](../../toys/tinmoon.tcl#L389-L392)):

```tcl
.c xview moveto [expr {$cx / double($W)}]
```

## Parallax

The sky, the stars, and the moon are far away, so they must not move with the ground. Each frame moves the items of the tag `sky` by the same distance as the camera, so they stay in the view. The far hills move by half the distance, so they seem to move at half the speed ([the code](../../toys/tinmoon.tcl#L393-L397)):

```tcl
set d [expr {$cx - $g(skyX)}]
.c move sky $d 0
.c move far [expr {$d * 0.5}] 0
set g(skyX) $cx
```

The message box and the mark of the pause move with the camera in the same way. The snippet has a world of 1,200 pixels and a balloon that drifts to the right. Watch the hills and the ground move at two speeds.

![A view of a wider world: stars, the moon, the balloon, far hills, and the ground](../../site/shots/widget-tm-world-light.png)

<!-- widget: tm-world; title: A world wider than the window; shot: set bx 500; set g(cam) 330; tick -->
```tcl
# A world of 1,200 pixels in a view of 340. The camera follows the balloon.
set VW 340; set VH 200; set W 1200
canvas .c -width $VW -height $VH -background #0d1726 -highlightthickness 0
pack .c
. configure -background #0d1726
.c configure -scrollregion [list 0 0 $W $VH]
# The sky moves with the camera, so it stays in the view.
for {set k 0} {$k < 30} {incr k} {
    set x [expr {($k * 131) % $VW}]; set y [expr {($k * 37) % 120}]
    .c create rectangle $x $y [expr {$x + 2}] [expr {$y + 2}] -width 0 -fill #dfe8ff -tags sky
}
.c create oval 250 18 290 58 -width 0 -fill #f3e6c0 -tags sky
# The far hills move at half the speed of the camera.
set pts {}; for {set x 0} {$x <= $W / 2 + $VW} {incr x 30} { lappend pts $x [expr {150 + 14 * sin($x / 47.0)}] }
.c create polygon 0 $VH {*}$pts [expr {$W / 2 + $VW}] $VH -width 0 -fill #16213a -tags far
# The ground and the pad stay in the world.
set pts {}; for {set x 0} {$x <= $W} {incr x 60} { lappend pts $x [expr {175 + 8 * sin($x / 90.0)}] }
.c create polygon 0 $VH {*}$pts $W $VH -width 0 -fill #1b2333
.c create rectangle 1080 168 1160 172 -width 0 -fill #6fd3a8
.c create oval 0 0 1 1 -width 0 -fill #f2a541 -tags bal
array set g {cam 0 skyX 0}
set bx 60
proc tick {} {
    global g bx W VW
    after 16 tick
    set bx [expr {$bx > $W - 40 ? 60 : $bx + 1.2}]
    .c coords bal [expr {$bx - 16}] 60 [expr {$bx + 16}] 96
    # The camera eases toward the balloon: 8 percent of the way in each frame.
    set want [expr {max(0, min($W - $VW, $bx - $VW / 2))}]
    set g(cam) [expr {$g(cam) + ($want - $g(cam)) * 0.08}]
    .c xview moveto [expr {$g(cam) / double($W)}]
    set d [expr {$g(cam) - $g(skyX)}]
    .c move sky $d 0
    .c move far [expr {$d * 0.5}] 0
    set g(skyX) $g(cam)
}
tick
```

## Items that stay in the view

On a touch screen, the bar of the heat shows beside the finger. Its place comes from the pointer, in the coordinates of the view. `.c canvasx 0` gives the x of the world at the left edge of the view, so the game adds it to put the bar in the world ([the code](../../toys/tinmoon.tcl#L481-L488)):

```tcl
set cx [expr {[.c canvasx 0] + min(max($x - 34, 12), $::VW - 12)}]
```

The same rule is true for each event of the pointer: `%x` is in the view, and `canvasx` turns it into the world.

![Tin Moon on a phone in landscape: the game fills the screen, with the pause mark at the top right and the balloon over the spires](../../site/shots/game-tinmoon-phone.png)

**Next:** [3. Wind, lift, and a drag](fly.md).
