# QA of the tag index and the spatial index of the canvas (ztk#1237,
# ztk#1238). Run it with:
#
#   ztk examples/qa-beta12/index.tcl
#
# What to see:
# - A grid of 200,000 small squares. The status line gives the time of
#   the create, and of each search below, in milliseconds.
# - "withtag rare" finds 200 items, "rare&&odd" finds 100 items, and
#   "overlapping" finds the items in one box. Each search takes less
#   than a few milliseconds.
# - Move the pointer over the grid: the square under the pointer turns
#   white at once, with no lag. The <Enter> and <Leave> of the items use
#   the pick of the canvas.
# - Drag with button 1 to scroll the view. The paint stays smooth.
# - Click "Shuffle" to move 1,000 squares at random. The searches give
#   the new results.

package require Tk
wm title . "Canvas index"
canvas .c -width 900 -height 600 -background #202428 -scrollregion {0 0 4000 2000}
label .status -anchor w -font TkFixedFont
button .shuffle -text Shuffle -command shuffle
pack .status -side bottom -fill x
pack .shuffle -side bottom -anchor e
pack .c -fill both -expand 1

proc ms {script} {
    set t [lindex [time {set r [uplevel 1 $script]}] 0]
    return [list [format %.2f [expr {$t / 1000.0}]] $r]
}

set colors {#3b6ea8 #4f8f5b #a8743b #8f4f86 #5b8f8f}
lassign [ms {
    for {set i 0} {$i < 200000} {incr i} {
        set x [expr {($i % 500) * 8}]
        set y [expr {($i / 500) * 5}]
        set tags [list cell]
        if {$i % 1000 == 0} {lappend tags rare}
        if {$i % 2 == 1} {lappend tags odd}
        .c create rectangle $x $y [expr {$x + 6}] [expr {$y + 4}] \
            -fill [lindex $colors [expr {$i % 5}]] -outline "" -tags $tags
    }
}] t_create

proc report {} {
    global t_create
    lassign [ms {llength [.c find withtag rare]}] t1 n1
    lassign [ms {llength [.c find withtag {rare&&odd}]}] t2 n2
    lassign [ms {llength [.c find overlapping 1000 500 1100 560]}] t3 n3
    lassign [ms {.c find closest 2001 1001}] t4 c4
    .status configure -text [format \
        "create %s ms | withtag rare: %d in %s ms | rare&&odd: %d in %s ms | overlapping: %d in %s ms | closest: %s in %s ms" \
        $t_create $n1 $t1 $n2 $t2 $n3 $t3 $c4 $t4]
}

.c bind cell <Enter> {%W itemconfigure current -fill white}
.c bind cell <Leave> {%W itemconfigure current -fill #3b6ea8}
bind .c <ButtonPress-1> {%W scan mark %x %y}
bind .c <B1-Motion> {%W scan dragto %x %y 1}

proc shuffle {} {
    for {set k 0} {$k < 1000} {incr k} {
        set id [expr {1 + int(rand() * 200000)}]
        .c move $id [expr {int(rand() * 400) - 200}] [expr {int(rand() * 400) - 200}]
        if {rand() < 0.2} {.c addtag rare withtag $id}
    }
    report
}

report
