# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A drag by ztk::inject from one listbox to another, in an after script
# with update. On a backend with the drag of the system (AppKit), the drag
# of an injected event is an in-app drag: the drag of the system waits for
# the real mouse and stops the program (issue 643). Prints "ok" and exits
# with 0 when the text arrives, or prints the fault and exits with 1.
# Use: ztk tests/dnd-inject.tcl, or ztk --headless tests/dnd-inject.tcl
listbox .a -height 4; listbox .b -height 4; .a insert end one; pack .a .b
tkdnd::drop_target register .b DND_Text
bind .a <B1-Motion> {ztk::dnd drag .a -text one}
bind .b <<Drop>> {.b insert end %D}
proc at {w dx dy} {
    list [expr {[winfo rootx $w] - [winfo rootx .] + $dx}] [expr {[winfo rooty $w] - [winfo rooty .] + $dy}]
}
after 300 {
    update
    lassign [at .a 20 8] ax ay
    lassign [at .b 20 20] bx by
    ztk::inject . motion $ax $ay
    ztk::inject . press 1 $ax $ay
    for {set k 1} {$k <= 8} {incr k} {
        ztk::inject . motion [expr {$ax + ($bx - $ax) * $k / 8}] [expr {$ay + ($by - $ay) * $k / 8}] -state 256
    }
    update
    ztk::inject . release 1 $bx $by
    update
    set got [.b get 0 end]
    if {$got eq "one"} {puts ok; exit 0}
    puts "fault: .b has {$got}, want {one}"
    exit 1
}
