# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The pixel part of the print check of build.tcl. For each page picture
# it reads the 1 px column inside the left margin, the 1 px column inside
# the right margin, and the 1 px row inside the top margin, and prints
# "FILE SIDE" when one pixel of a line has a gray below 0.98 of white.
# The gray is the luma of Rec. 709. It prints nothing when each edge is
# white.
# Run: ztk --headless --allow file edges.tcl MARGIN PNG...
# MARGIN is the margin of the page in pixels.
set m [lindex $argv 0]
proc dark {img x y} {
    lassign [$img get $x $y] r g b
    expr {0.2126 * $r + 0.7152 * $g + 0.0722 * $b < 0.98 * 255}
}
foreach png [lrange $argv 1 end] {
    set img [image create photo -file $png]
    set w [image width $img]
    set h [image height $img]
    set lines [list left [list $m $m 0 1 [expr {$h - 2 * $m}]] \
        right [list [expr {$w - $m - 1}] $m 0 1 [expr {$h - 2 * $m}]] \
        top [list $m $m 1 0 [expr {$w - 2 * $m}]]]
    foreach {side line} $lines {
        lassign $line x y dx dy n
        for {set i 0} {$i < $n} {incr i} {
            if {[dark $img [expr {$x + $i * $dx}] [expr {$y + $i * $dy}]]} {
                puts "$png $side"
                break
            }
        }
    }
    image delete $img
}
exit
