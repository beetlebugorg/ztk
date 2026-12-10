# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs each example of docs/drag-and-drop.md and checks what it does, with
# ztk::inject and event generate. tests/dnd-docs.sh writes the examples
# into a folder as s0.tcl, s1.tcl, and so on, and runs this file in
# ztk --headless with the folder as its argument. It prints one line for
# each check and exits with 1 when a check fails.
set dir [lindex $argv 0]
cd $dir
set ::failed 0
proc fresh {} { foreach w [winfo children .] { destroy $w } }
proc ok {name cond} { puts "[expr {$cond ? "ok" : "FAIL"}]: $name"; if {!$cond} { set ::failed 1 } }
proc at {w dx dy} { list [expr {[winfo rootx $w]-[winfo rootx .]+$dx}] [expr {[winfo rooty $w]-[winfo rooty .]+$dy}] }
proc drag {from to} {
    lassign $from ax ay; lassign $to bx by
    ztk::inject . motion $ax $ay; ztk::inject . press 1 $ax $ay
    for {set k 1} {$k <= 8} {incr k} { ztk::inject . motion [expr {$ax+($bx-$ax)*$k/8}] [expr {$ay+($by-$ay)*$k/8}] -state 256 }
    update
}
set f [open hello.bin wb]; puts -nonewline $f "abc\x00\xff"; close $f
source $dir/s0.tcl; update
event generate .drop <<Drop:DND_Files>> -data [list [file normalize hello.bin]]
ok files-read [expr {[.drop cget -text] eq "hello.bin: 5 bytes"}]
fresh; source $dir/s1.tcl; update
event generate .notes <<Drop:DND_Text>> -data "hello"
ok text [expr {[.notes get 1.0 end-1c] eq "hello"}]
fresh; source $dir/s2.tcl; update; source $dir/s3.tcl
ok both [expr {[.any cget -text] eq "2 files"}]
# in-app drag from a source label to .bin, which shows highlight and the drop
fresh; source $dir/s4.tcl; label .src -text src; pack .src; update
bind .src <B1-Motion> {ztk::dnd drag .src -text hi}
drag [at .src 5 5] [at .bin 20 20]
ok highlight [expr {"drop" in [ztk::class .bin]}]
bind .bin <<DropPosition>> {puts "over .bin at %x,%y"}
bind .bin <<DropPosition>> {}
lassign [at .bin 20 20] bx by
ztk::inject . motion [expr {$bx+1}] $by -state 256
ztk::inject . release 1 $bx $by; update
ok dropped [expr {[.bin cget -text] eq "Got it" && "drop" ni [ztk::class .bin]}]
# drag a file to a target of the app
fresh; source $dir/s5.tcl; label .t -text target; pack .t; update
tkdnd::drop_target register .t DND_Files
bind .t <<Drop:DND_Files>> {set ::gotf %D}
drag [at .file 10 5] [at .t 5 5]
lassign [at .t 5 5] tx ty; ztk::inject . release 1 $tx $ty; update
ok file-move [expr {$::gotf eq [list $::path] && [.file cget -text] eq "Moved"}]
fresh; source $dir/s6.tcl; update
ok entry 1
fresh; source $dir/s7.tcl; update
drag [at .todo 20 8] [at .done 30 30]
ok list-lit [expr {"drop" in [ztk::class .done]}]
lassign [at .done 30 30] bx by; ztk::inject . release 1 $bx $by; update
ok list-move [expr {[.done get 0 end] eq {{Write the report}} && [.todo size] == 2}]
fresh; source $dir/s8.tcl; update
lassign [.list bbox 0] x y; lassign [.list bbox 3] x3 y3
drag [at .list [expr {$x+5}] [expr {$y+3}]] [at .list [expr {$x+5}] [expr {$y3+3}]]
lassign [at .list [expr {$x+5}] [expr {$y3+3}]] rx ry; ztk::inject . release 1 $rx $ry; update
ok reorder [expr {[.list get 0 end] eq "Bread Cheese Dates Apples Eggs"}]
exit $::failed
