# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks examples/dnd.tcl in ztk --headless, in the scheme of the run
# (tests/dnd-example.sh runs it light and with --dark): the colors of the
# lists and of the box come from the theme and stay the same after a
# drag, a target has the class drop while a drag is over it, a task moves
# from one list to the other, and a drop of text and of a file on the box
# shows them. It prints one line for each check and exits with 1 when a
# check fails.
lassign $argv example shot
set ::failed 0
proc ok {name cond} { puts "[expr {$cond ? "ok" : "FAIL"}]: $name"; if {!$cond} { set ::failed 1 } }
proc at {w dx dy} { list [expr {[winfo rootx $w]-[winfo rootx .]+$dx}] [expr {[winfo rooty $w]-[winfo rooty .]+$dy}] }
proc drag {from to} {
    lassign $from ax ay; lassign $to bx by
    ztk::inject . motion $ax $ay; ztk::inject . press 1 $ax $ay
    for {set k 1} {$k <= 8} {incr k} { ztk::inject . motion [expr {$ax+($bx-$ax)*$k/8}] [expr {$ay+($by-$ay)*$k/8}] -state 256 }
    update
}
# The brightness of a color, 0 to 255.
proc luma {c} { lassign [winfo rgb . $c] r g b; expr {(0.299*$r + 0.587*$g + 0.114*$b) / 257} }
source $example
update
set dark [expr {[ztk::style scheme] eq "dark"}]
set before [list [.lists.todo cget -background] [.lists.done cget -background] [.box cget -background]]
foreach w {.lists.todo .lists.done .box} c $before {
    ok "$w bg fits the scheme" [expr {$dark ? [luma $c] < 96 : [luma $c] > 160}]
}

# A task from To do to Done: Done is marked during the drag, and after it
# each list has its color again.
drag [at .lists.todo 20 8] [at .lists.done 30 30]
ok done-marked [expr {"drop" in [ztk::class .lists.done]}]
lassign [at .lists.done 30 30] bx by; ztk::inject . release 1 $bx $by; update
ok moved [expr {[.lists.done get 0 end] eq {{Write the report}} && [.lists.todo size] == 3}]
ok unmarked [expr {"drop" ni [ztk::class .lists.done] && "drop" ni [ztk::class .lists.todo]}]

# Text and a file on the box: the mark comes and goes, and the box shows
# the drop.
event generate .box <<DropEnter>>; update
ok box-marked [expr {"drop" in [ztk::class .box]}]
event generate .box <<DropLeave>>; update
event generate .box <<Drop:DND_Text>> -data "hello there"; update
ok box-text [expr {[.box cget -text] eq "Text: hello there"}]
set f [file join [file dirname [file normalize $shot]] dnd-example.bin]
set ch [open $f wb]; puts -nonewline $ch "abc\x00\xff"; close $ch
event generate .box <<DropEnter>>; event generate .box <<DropLeave>>
event generate .box <<Drop:DND_Files>> -data [list $f]; update
ok box-file [expr {[.box cget -text] eq "dnd-example.bin: 5 bytes"}]
file delete $f
ok box-unmarked [expr {"drop" ni [ztk::class .box]}]
ok same-colors [expr {[list [.lists.todo cget -background] [.lists.done cget -background] [.box cget -background]] eq $before}]

# The box gets the height of the window below the lists.
wm geometry . 500x420; update
# The space below the lists, less the pady of 12 above and below the box.
ok box-fills [expr {[winfo height .box] >= [winfo height .] - [winfo height .lists] - 24 && [winfo height .box] > 100}]
if {$::failed} { exit 1 }
