# QA of -transform and the widget command transform of the canvas
# (ztk#1241). Run it with:
#
#   ztk examples/qa-beta12/transform.tcl
#
# What to see:
# - Left: a gray square, and the same square in blue with a transform
#   that turns it by 30 degrees around its middle. The blue one turns by
#   6 more degrees every 100 ms, around its middle.
# - Middle: a green oval scaled by 2 along x, and a skewed polygon.
# - Right: a line and a dashed rectangle with a scale of 1.5.
# - Move the pointer over a shape: the shape under the pointer gets a
#   thick black outline, also where only the turned shape is (the pick
#   follows the transform). The status line gives the item, its
#   coordinates (they do not change), its matrix, and its bbox.
# - Drag a shape with button 1: it moves by its translation.

package require Tk
wm title . "Canvas transform"
canvas .c -width 760 -height 420 -background white
label .status -anchor w -font TkFixedFont
pack .status -side bottom -fill x
pack .c -fill both -expand 1

.c create rectangle 60 120 200 260 -fill #d0d0d0 -outline ""
set spin [.c create rectangle 60 120 200 260 -fill #3b6ea8 -width 4 -outline #1b3e68 -tags shape]
.c transform $spin rotate 30 130 190

set ov [.c create oval 300 80 360 160 -fill #4f8f5b -width 3 -tags shape]
.c transform $ov scale 2 1 330 120
set pg [.c create polygon 300 240 380 240 380 320 300 320 -fill #a8743b -tags shape]
.c transform $pg skew 30 0 340 280

set ln [.c create line 520 80 700 160 -width 6 -fill #8f4f86 -capstyle round -tags shape]
.c transform $ln scale 1.5 1.5 610 120
set rc [.c create rectangle 540 240 640 320 -dash {6 4} -width 3 -tags shape]
.c transform $rc scale 1.5 1.5 590 280

proc show {id} {
    .status configure -text [format "item %s | coords %s | transform %s | bbox %s" \
        $id [.c coords $id] [.c transform $id] [.c bbox $id]]
}
.c bind shape <Enter> {%W itemconfigure current -outline black -width 6; show [%W find withtag current]}
.c bind shape <Leave> {%W itemconfigure current -outline "" -width 3}
.c bind shape <ButtonPress-1> {set ::drag [list [%W find withtag current] %x %y]}
.c bind shape <B1-Motion> {
    lassign $::drag id x y
    %W move $id [expr {%x - $x}] [expr {%y - $y}]
    set ::drag [list $id %x %y]
    show $id
}

proc turn {} {
    global spin
    .c transform $spin rotate 6 {*}[.c transform $spin map 130 190]
    after 100 turn
}
turn
