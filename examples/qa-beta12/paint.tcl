# QA of the paints of the canvas: gradients, a pattern, paint layers,
# and opacity (ztk#1255). Run it with:
#
#   ztk examples/qa-beta12/paint.tcl
#
# What to see:
# - Row 1, left to right: a rectangle with a linear gradient from blue
#   at the left to white at the right; a circle with a radial gradient,
#   light in the middle and dark at the edge, with its focus up and to
#   the left; a square with a conic gradient that goes once around the
#   colors of a color wheel.
# - Row 2: a square with a pattern of a small checker photo; a star
#   path with two fill layers (orange, then a white gradient at half
#   opacity over it) and two stroke layers (a wide dark one under a thin
#   yellow dashed one); a rectangle with `-spread reflect`: the gradient
#   goes there and back three times.
# - Row 3: three red squares over a black bar, with `-opacity` 1, 0.6,
#   and 0.25. The bar shows through more from left to right.
# - Click "Change the gradient": the stops of the linear gradient of row
#   1 change to green and black, and each item with it paints again.

package require Tk
wm title . "Canvas paint"
canvas .c -width 720 -height 500 -background #f4f4f4
button .change -text "Change the gradient" -command {
    .c paint configure blue -stops {0 #208020 1 black}
}
pack .change -side bottom -anchor e
pack .c -fill both -expand 1

.c paint create blue -type linear -from {0 0} -to {1 0} -stops {0 #2050c0 1 white}
.c create rectangle 30 30 230 150 -outline #303030 -fills {{paint blue}}

.c paint create ball -type radial -center {0.5 0.5} -radius 0.5 -focus {0.35 0.35} \
    -stops {0 #fff0c0 0.6 #e08020 1 #602000}
.c create oval 270 30 390 150 -outline "" -fills {{paint ball}}

.c paint create wheel -type conic -center {0.5 0.5} -angle 0 \
    -stops {0 red 0.17 yellow 0.33 lime 0.5 cyan 0.67 blue 0.83 magenta 1 red}
.c create rectangle 440 30 560 150 -outline "" -fills {{paint wheel}}

image create photo checker -width 16 -height 16
checker put #404040 -to 0 0 8 8
checker put #404040 -to 8 8 16 16
checker put #d0d0d0 -to 8 0 16 8
checker put #d0d0d0 -to 0 8 8 16
.c paint create check -type pattern -image checker -units canvas
.c create rectangle 30 190 150 310 -outline black -fills {{paint check}}

.c paint create shine -type linear -from {0 0} -to {0 1} -stops {0 white 1 #ffffff00}
.c create path {M 270 190 L 290 240 L 340 240 L 300 270 L 315 320 L 270 290 L 225 320 L 240 270 L 200 240 L 250 240 Z} \
    -fills {{paint #f08020} {paint shine opacity 0.5}} \
    -strokes {{paint #402010 width 8 join round} {paint yellow width 2 dash {6 4}}}

.c paint create bands -type linear -from {0 0} -to {0.33 0} -spread reflect -stops {0 #8f4f86 1 white}
.c create rectangle 440 190 680 310 -outline "" -fills {{paint bands}}

.c create rectangle 20 380 700 420 -fill black -outline ""
foreach x {60 280 500} op {1 0.6 0.25} {
    .c create rectangle $x 350 [expr {$x + 160}] 450 -fill red -outline "" -opacity $op
    .c create text [expr {$x + 80}] 470 -text "-opacity $op"
}
