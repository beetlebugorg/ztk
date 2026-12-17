# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks -maxwidth and -anchor of the on-screen keyboard (ztk#2444) in
# ztk --headless on a wide window: the keys stay in the span of each
# anchor, a tap beside the keyboard reaches the app, the popups of the
# keys at the two ends stay in the span, and -maxwidth 0 gives the full
# width. It prints one line for each failed check, and its result is 1
# when a check fails (src/tests/keyboard.zig).
set ::failed 0
proc ok {name cond} { if {![uplevel 1 [list expr $cond]]} { puts "FAIL: $name"; set ::failed 1 } }
wm geometry . 2560x1440
entry .e
pack .e -side top -fill x
frame .f
pack .f -fill both -expand 1
ztk::keyboard configure -mode on -languages {en-US}
focus -force .e
update
proc span {} {
    set x0 1e9; set x1 -1
    foreach k [ztk::keyboard keys] {
        lassign $k - - x y w h
        if {$x < $x0} { set x0 $x }
        if {$x + $w > $x1} { set x1 [expr {$x + $w}] }
    }
    list $x0 $x1
}
proc center {k} { lassign $k - - x y w h; list [expr {$x + $w/2}] [expr {$y + $h/2}] }
set full [span]
ok full {[lindex $full 0] < 50 && [lindex $full 1] > 2510}
foreach {a lo hi} {left 0 1100 center 730 1830 right 1460 2560} {
    ztk::keyboard configure -maxwidth 1100 -anchor $a
    update
    lassign [span] x0 x1
    ok span-$a {$x0 >= $lo && $x1 <= $hi && $x1 - $x0 > 1000}
    ok width-$a {[dict get [ztk::keyboard state] width] == 1100}
}
# A tap beside a keyboard at the left goes to the app.
ztk::keyboard configure -anchor left
update
set k [lindex [ztk::keyboard keys] 0]
lassign [center $k] - ky
set ::hit 0
bind .f <ButtonPress-1> { set ::hit 1 }
ztk::inject . touch down 1 2000 $ky; update
ztk::inject . touch up 1 2000 $ky; update
ok beside {$::hit == 1 && [ztk::keyboard pressed] eq ""}
# The popups of the first and the last key stay in the span.
foreach a {left right} {
    ztk::keyboard configure -maxwidth 400 -anchor $a
    update
    lassign [span] x0 x1
    set ks {}
    foreach k [ztk::keyboard keys] { if {[string length [lindex $k 1]] == 1} { lappend ks $k } }
    foreach k [list [lindex $ks 0] [lindex $ks end]] {
        lassign [center $k] cx cy
        ztk::inject . touch down 1 $cx $cy; update
        set p [ztk::keyboard pressed]
        if {[dict exists $p popup] && [llength [dict get $p popup]] == 4} {
            lassign [dict get $p popup] px py pw ph
            ok popup-$a-$cx {$px >= $x0 && $px + $pw <= $x1}
        }
        ztk::inject . touch up 1 $cx $cy; update
    }
}
ztk::keyboard configure -maxwidth 0
update
ok back-full {[span] eq $full}
ok bad-anchor {[catch {ztk::keyboard configure -anchor top}]}
ok bad-width {[catch {ztk::keyboard configure -maxwidth -1}]}
set ::failed
