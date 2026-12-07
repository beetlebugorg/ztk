# gap: a linear-gradient of 3 stops costs a frame about 1.5 times the draw of one of 2 stops, for the same area (800x1280)
# repo: ztk
# timeout: 60
# A frame of 800 x 1280, painted with a flat color, a 2-stop, and a 3-stop linear-gradient at
# 135deg, in turns. Each ztk::snapshot draws the frame (and encodes the PNG, the same for each);
# the median of 31 each. The cost of a gradient is its time less the flat one's. Fixed: 3 stops
# cost at most 1.25 times 2 stops.
wm geometry . 800x1280
set bg(flat) "#1e3a8a"
set bg(two)  "linear-gradient(135deg, #1e3a8a, #06694c)"
set bg(three) "linear-gradient(135deg, #1e3a8a, #1e40af, #06694c)"
foreach k {flat two three} { ztk::style add "Frame.$k { background: $bg($k); }" }
frame .f
pack .f -fill both -expand 1
foreach k {flat two three} { set t($k) {} }
for {set i 0} {$i < 31} {incr i} {
    foreach k {flat two three} {
        ztk::class .f remove flat two three
        ztk::class .f add $k
        update idletasks
        set t0 [clock microseconds]
        ztk::snapshot .
        lappend t($k) [expr {([clock microseconds] - $t0) / 1000.0}]
    }
}
proc med {l} { lindex [lsort -real $l] [expr {[llength $l] / 2}] }
foreach k {flat two three} { set m($k) [med $t($k)]; puts [format "%-5s %6.2f ms  %s" $k $m($k) $bg($k)] }
set c2 [expr {$m(two) - $m(flat)}]
set c3 [expr {$m(three) - $m(flat)}]
set r [expr {$c2 > 0 ? $c3 / $c2 : 0}]
puts [format "the gradient's cost: 2 stops %.2f ms, 3 stops %.2f ms (%.2f times)" $c2 $c3 $r]
exit [expr {$r > 1.25}]
