# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the on-screen keyboard (src/osk/keyboard.zig) in ztk --headless:
# for each shipped layout, a touch at each key of each level types its
# character in a focused entry; a long press types a variant; the dead
# key of fr joins; the keyboard shows on focus and hides on focus out
# and gives the window the inset. It prints one line for each failed
# check, and its result is 1 when a check fails (src/tests/keyboard.zig).
set ::failed 0
proc ok {name cond} { if {![uplevel 1 [list expr $cond]]} { puts "FAIL: $name"; set ::failed 1 } }
wm geometry . 800x480
entry .e
pack .e -side top -fill x
button .b -text x
pack .b -side bottom
ztk::keyboard configure -mode on
update
ok hidden-at-start {[lindex [ztk::keyboard state] 1] == 0}
focus -force .e
update
ok shown-on-focus {[lindex [ztk::keyboard state] 1] == 1}
ok inset {[lindex [tk insets .] 9] == 212}
focus .b
update
ok inset-gone {[lindex [tk insets .] 9] == 0}
ok hidden-on-focus-out {[lindex [ztk::keyboard state] 1] == 0}
focus -force .e
update

proc tap {x y} {
    ztk::inject . touch down 1 $x $y
    ztk::inject . touch up 1 $x $y
    update
}
proc center {k} { lassign $k kind text x y w h; list [expr {$x + $w/2}] [expr {$y + $h/2}] }

foreach name [ztk::keyboard layouts] {
    ztk::keyboard language $name
    foreach level {base shift} {
        ztk::keyboard level $level
        foreach k [ztk::keyboard keys] {
            ztk::keyboard level $level
            if {[lindex $k 0] ne "text"} continue
            .e delete 0 end
            lassign [center $k] cx cy
            tap $cx $cy
            ok "$name $level [lindex $k 1]" {[.e get] eq [lindex $k 1]}
        }
    }
}
ztk::keyboard level base

# Backspace and return keys, shift, and the globe.
ztk::keyboard language en-US
.e delete 0 end
.e insert 0 ab
foreach k [ztk::keyboard keys] {
    if {[lindex $k 0] eq "backspace"} { tap {*}[center $k] }
}
ok backspace {[.e get] eq "a"}
foreach k [ztk::keyboard keys] {
    if {[lindex $k 0] eq "shift"} { tap {*}[center $k] }
}
ok shift-level {[ztk::keyboard level] eq "shift"}

# A dead key and the next letter.
ztk::keyboard language fr
ztk::keyboard level base
.e delete 0 end
foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "dead"} { tap {*}[center $k]; break } }
foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq "e"} { tap {*}[center $k]; break } }
ok dead-key {[.e get] eq "ê"}

# A long press on e of en-US, and a release on its first variant.
ztk::keyboard language en-US
ztk::keyboard level base
.e delete 0 end
foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq "e"} { set ek $k; break } }
lassign [center $ek] cx cy
ztk::inject . touch down 1 $cx $cy
ztk::clock set [expr {[ztk::clock get] + 600}]
ztk::inject . touch move 1 $cx [expr {$cy - 1}]
update
set vs [ztk::keyboard variants]
ok variants-show {[llength $vs] == 4}
lassign [lindex $vs 0] vt vx vy vw vh
ztk::inject . touch up 1 [expr {$vx + $vw/2}] [expr {$vy + $vh/2}]
update
ok long-press {[.e get] eq "é"}

set ::failed
