# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The speed guard of the CPU renderer (ztk#2457, ztk#2458): it times one
# ztk::snapshot of a window of 800 by 1280 in each case below, and gives
# each time as a ratio to the time of a flat frame of the same size. A
# ratio does not depend on the speed of the machine, so one floor file
# serves each machine. Run it with a ReleaseFast build.
#
#   ztk --headless tools/speed-guard.tcl show            prints the ratios
#   ztk --headless --allow file,channels tools/speed-guard.tcl check FLOOR
#       fails when a ratio is more than 1.5 times its floor
#   ztk --headless --allow file,channels tools/speed-guard.tcl record FLOOR
#       writes the ratios of this build as the floor
#
# The cases:
#   grad2  a frame with a linear-gradient of 2 stops at 135 degrees
#   grad3  the same with 3 stops
#   photo  a label with a photo of the gradient, made once
#   fill   a label with a photo of two flat colors
#   slant  a canvas with 48 slanted filled polygons that cover it (ztk#2474)
#   items  a canvas with 10 000 rectangles in view (ztk#1240)
#   change the same canvas, with 1 000 items that change their fill before
#          each snapshot
#   find   5 000 searches of a small area in that canvas, with no snapshot
#   move   50 000 moves of one item of that canvas, with no snapshot
# Each time is the fastest of 15 runs, after 3 that are not counted: the
# fastest is the steadiest on a busy machine. A flat frame is timed next to
# each run, so the two times of a ratio come from the same moment. `check`
# times a case that is over its limit up to 2 times more, and takes the
# least ratio: a slow build is slow each time, and a busy machine is not.

set mode [lindex $argv 0]
set floor_file [lindex $argv 1]
set limit 1.5

wm geometry . 800x1280
ztk::style add {Frame.flat { background: #1e3a8a; }}
ztk::style add {Frame.grad2 { background: linear-gradient(135deg, #1e3a8a, #06694c); }}
ztk::style add {Frame.grad3 { background: linear-gradient(135deg, #1e3a8a, #1e40af, #06694c); }}
frame .f
pack .f -fill both -expand 1
label .l -borderwidth 0 -highlightthickness 0
ztk::class .f add grad3
# The window of the flat frame that each case is timed against.
toplevel .flat
wm geometry .flat 800x1280
frame .flat.f
pack .flat.f -fill both -expand 1
ztk::class .flat.f add flat
update
image create photo photo -data [ztk::snapshot .]
image create photo fill -width 800 -height 1280
fill put #3366cc -to 0 0 800 1280
fill put #cc6633 -to 0 0 400 640

# The fastest time of BODY in microseconds, by default of a snapshot, and
# the fastest time of a flat frame between the runs of it.
proc timeIt {{body {ztk::snapshot .}}} {
    update
    for {set i 0} {$i < 3} {incr i} { eval $body; ztk::snapshot .flat }
    set ts {}
    set fs {}
    for {set i 0} {$i < 15} {incr i} {
        set t0 [clock microseconds]
        eval $body
        lappend ts [expr {[clock microseconds] - $t0}]
        # The paint of the other window is no part of the flat frame.
        ztk::snapshot .flat
        set t0 [clock microseconds]
        ztk::snapshot .flat
        lappend fs [expr {[clock microseconds] - $t0}]
    }
    return [list [lindex [lsort -integer $ts] 0] [lindex [lsort -integer $fs] 0]]
}

proc frameCase {k} {
    place forget .l
    ztk::class .f remove flat grad2 grad3
    ztk::class .f add $k
    return [timeIt]
}

proc photoCase {p} {
    .l configure -image $p
    place .l -x 0 -y 0
    return [timeIt]
}

proc slantCase {} {
    place forget .l
    destroy .c
    canvas .c -highlightthickness 0 -background white
    place .c -x 0 -y 0 -width 800 -height 1280
    for {set i 0} {$i < 48} {incr i} {
        set a [expr {2080.0 * $i / 48}]
        set b [expr {2080.0 * ($i + 1) / 48}]
        .c create polygon $a 0 $b 0 0 $b 0 $a -outline "" -fill [format #%02x%02x%02x [expr {150 + $i}] 220 240]
    }
    return [timeIt]
}

# The canvas of the cases items, change, find, and move: 100 by 100
# rectangles of 7 by 12 pixels.
proc gridCanvas {} {
    if {[winfo exists .c] && [llength [.c find all]] == 10000} return
    place forget .l
    destroy .c
    canvas .c -highlightthickness 0 -background white
    place .c -x 0 -y 0 -width 800 -height 1280
    set coords {}
    for {set i 0} {$i < 10000} {incr i} {
        set x [expr {8 * ($i % 100)}]
        set y [expr {12.8 * ($i / 100)}]
        lappend coords $x $y [expr {$x + 7}] [expr {$y + 12}]
    }
    .c bulk create rectangle $coords -fill #3366cc -outline ""
}

# Times the case K, and gives the time and its ratio to a flat frame.
proc runCase {k} {
    switch -- $k {
        grad2 - grad3 { set r [frameCase $k] }
        photo - fill { set r [photoCase $k] }
        slant { set r [slantCase] }
        items { gridCanvas; set r [timeIt] }
        change {
            gridCanvas
            set r [timeIt {
                set c [lindex {#cc6633 #33cc66} [expr {[incr ::step] % 2}]]
                for {set k 1} {$k <= 10000} {incr k 10} { .c itemconfigure $k -fill $c }
                ztk::snapshot .
            }]
        }
        find {
            gridCanvas
            set r [timeIt {
                for {set k 0} {$k < 5000} {incr k} { .c find overlapping [expr {$k % 500}] [expr {$k % 500}] [expr {$k % 500 + 20}] [expr {$k % 500 + 20}] }
            }]
        }
        move {
            gridCanvas
            set r [timeIt {
                for {set k 0} {$k < 50000} {incr k} { .c move 5050 [expr {$k % 2 ? 1 : -1}] 0 }
            }]
        }
    }
    lassign $r time flat
    return [list $time [format %.2f [expr {double($time) / $flat}]]]
}

set step 0
set cases {grad2 grad3 photo fill slant items change find move}
foreach k $cases { lassign [runCase $k] t($k) r($k) }

switch -- $mode {
    record {
        set fh [open $floor_file w]
        puts $fh "# The ratios of tools/speed-guard.tcl: the time of a snapshot of each case\n# to the time of a flat frame. tools/speed-guard.tcl record writes them."
        foreach k $cases { puts $fh "$k $r($k)" }
        close $fh
        puts "speed-guard: wrote $floor_file"
    }
    check {
        set fh [open $floor_file]
        set floor {}
        foreach line [split [read $fh] \n] {
            if {[string match #* $line] || [llength $line] != 2} continue
            dict set floor {*}$line
        }
        close $fh
        set bad 0
        foreach k $cases {
            set f [dict get $floor $k]
            for {set again 0} {$again < 2 && $r($k) > $f * $limit} {incr again} {
                set r($k) [expr {min($r($k), [lindex [runCase $k] 1])}]
            }
            set ok [expr {$r($k) <= $f * $limit}]
            if {!$ok} { incr bad }
            puts [format "%-6s %6.2f  floor %5.2f  %s" $k $r($k) $f [expr {$ok ? "ok" : "SLOW: more than $limit times the floor"}]]
        }
        exit [expr {$bad > 0}]
    }
    default {
        foreach k $cases { puts [format "%-6s %6.2f  (%d us)" $k $r($k) $t($k)] }
    }
}
exit 0
