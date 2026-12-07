# QA of the path item and of the widget command path of the canvas
# (ztk#1252). Run it with:
#
#   ztk examples/qa-beta12/path.tcl
#
# What to see:
# - Top left: a red heart made of two cubic curves, with a dark outline.
# - Top middle: a blue square with a square hole (-fillrule evenodd).
#   Click it: the rule changes to nonzero and the hole fills. Click
#   again for evenodd.
# - Top right: an orange wave of quadratic curves and an arc.
# - A small black dot runs along the heart: `path point` gives its place
#   at each step.
# - Bottom left: the outline of a thick green line (`path outline`), as
#   a new path item with a thin red outline, so the edge of the stroke
#   shows.
# - Bottom middle: the flattened heart (`path flatten` with a tolerance
#   of 4), drawn as a polygon with straight sides.
# - The status line gives `path data` of the oval at the bottom right.

package require Tk
wm title . "Canvas path"
canvas .c -width 760 -height 460 -background white
label .status -anchor w -font TkFixedFont -wraplength 740 -justify left
pack .status -side bottom -fill x
pack .c -fill both -expand 1

set heart [.c create path {M 120 70 C 120 40 60 40 60 90 C 60 130 120 160 120 180 C 120 160 180 130 180 90 C 180 40 120 40 120 70 Z} \
    -fill #d04040 -outline #602020 -width 3]
set holed [.c create path {M 260 40 h 140 v 140 h -140 z M 300 80 h 60 v 60 h -60 z} \
    -fill #3b6ea8 -outline "" -fillrule evenodd]
.c bind $holed <Button-1> {
    set r [.c itemcget $holed -fillrule]
    .c itemconfigure $holed -fillrule [expr {$r eq "evenodd" ? "nonzero" : "evenodd"}]
}
.c create path {M 460 110 Q 490 40 520 110 T 580 110 T 640 110 A 40 40 0 0 1 720 110} \
    -outline #d08020 -width 5 -capstyle round

set dot [.c create oval 0 0 8 8 -fill black -outline ""]
set step 0
proc run {} {
    global heart dot step
    lassign [.c path point $heart [expr {($step % 200) / 200.0}]] x y
    .c coords $dot [expr {$x - 4}] [expr {$y - 4}] [expr {$x + 4}] [expr {$y + 4}]
    incr step
    after 30 run
}
run

set thick [.c create line 60 300 140 260 200 330 -width 18 -fill #4f8f5b -joinstyle round -capstyle round]
set out [.c path outline $thick]
.c itemconfigure $out -fill "" -outline #d04040 -width 1

set flat [.c path flatten $heart 4]
.c create path $flat -outline #303030 -fill #f0c0c0 -width 1
.c move [expr {[lindex [.c find all] end]}] 200 200

set ov [.c create oval 540 280 700 400 -outline #8f4f86 -width 3]
.status configure -text "path data of the oval: [.c path data $ov]"
