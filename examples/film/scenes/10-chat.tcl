# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 9. Talk: a chat app. A concept mock-up: it looks like an app and only
# plays a demo.

proc sceneChat {} {
    set c [stage #ffffff]
    $c create rectangle 0 0 330 720 -fill #f4f5f7 -outline ""
    $c create text 24 34 -anchor w -text "Messages" -fill #111 -font {Helvetica 22 bold}
    foreach n {"Ada" "Linus" "Grace" "Ken" "Margaret"} y {100 170 240 310 380} col {#ff9f43 #54a0ff #5f27cd #10ac84 #ee5253} {
        $c create oval 24 [expr {$y-24}] 72 [expr {$y+24}] -fill $col -outline ""
        $c create text 48 $y -text [string index $n 0] -fill white -font {Helvetica 18 bold}
        $c create text 88 [expr {$y-10}] -anchor w -text $n -fill #111 -font {Helvetica 14 bold}
        $c create text 88 [expr {$y+12}] -anchor w -text "Did you see the new ztk?" -fill #777 -font {Helvetica 11}
    }
    $c create rectangle 0 [expr {100-34}] 330 [expr {100+34}] -fill #e3e8ff -outline ""
    $c raise all
    $c create text 360 34 -anchor w -text "Ada" -fill #111 -font {Helvetica 18 bold}
    $c create line 330 64 1280 64 -fill #e5e7eb
    $c create rectangle 350 660 1260 704 -fill #f4f5f7 -outline ""
    $c create text 370 682 -anchor w -text "iMessage" -fill #999 -font {Helvetica 13}
    set ::chatY 90
    set ::chat {
        them "Did you see the new ztk?"
        me "Yes! One Tcl script, and it runs on my phone too"
        them "Real GPU drawing, real menus, real fonts"
        me "I built a music player in an afternoon \U1F3B5"
        them "Send it!"
        me "Done. Same script on Windows, Mac, Linux, and the web"
    }
    chatStep $c 0
}
proc chatStep {c i} {
    if {$i >= [llength $::chat]} return
    lassign [lrange $::chat $i [expr {$i+1}]] who msg
    set me [expr {$who eq "me"}]
    set id [$c create text 0 0 -anchor nw -text $msg -font {Helvetica 16} -fill [expr {$me ? "white" : "#111"}] -width 480]
    lassign [$c bbox $id] x0 y0 x1 y1
    set w [expr {$x1 - $x0}]; set h [expr {$y1 - $y0}]
    set x [expr {$me ? 1240 - $w - 28 : 370}]
    set bg [expr {$me ? "#0a84ff" : "#e9e9eb"}]
    set b [$c create rectangle $x $::chatY [expr {$x + $w + 28}] [expr {$::chatY + $h + 20}] -fill $bg -outline ""]
    $c coords $id [expr {$x + 14}] [expr {$::chatY + 10}]
    $c raise $id
    set ::chatY [expr {$::chatY + $h + 34}]
    sparkle [el]
    later 620 [list chatStep $c [expr {$i + 2}]]
}
