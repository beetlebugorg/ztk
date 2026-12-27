# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Random texts, and where the word keys of a text widget go from each
# place in them (ztk#2522). It runs in wish and in ztk, and gives the
# same lines in both: the name of the event, the text, and the place of
# the insert cursor after the event for each place before it. In a text
# with `win`, an embedded window is at the place after it. In a text with
# `elide`, the characters 1.2 and 1.3 do not show.
#
# To write the results of wish:
#   LC_ALL=C.UTF-8 xvfb-run -a wish8.6 textwords.tcl > textwords-86.txt
#   LC_ALL=C.UTF-8 xvfb-run -a wish9.1 textwords.tcl > textwords-91.txt
expr {srand(7)}
proc pick l {lindex $l [expr {int(rand()*[llength $l])}]}
proc word_keys count {
    set lines {}
    pack [text .t -width 40 -height 10]
    label .t.b -text x
    update
    focus -force .t
    update
    .t tag configure e -elide 1
    for {set n 0} {$n < $count} {incr n} {
        set s ""
        set k [expr {3 + int(rand()*12)}]
        for {set i 0} {$i < $k} {incr i} {
            append s [pick [list a b cd " " " " "  " \n . , - _ \u00e9 "\t" 4 "(" \u6f22 ' foo]]
        }
        .t delete 1.0 end
        .t insert end $s
        set what {}
        if {$n % 4 == 3} {
            set at 1.[expr {int(rand()*4)}]
            catch {destroy .t.b}
            label .t.b -text x
            .t window create $at -window .t.b
            lappend what win $at
        }
        if {$n % 5 == 4} {.t tag add e 1.2 1.4; lappend what elide}
        update idletasks
        foreach ev {<Control-Left> <Control-Right> <Shift-Control-Left> <Shift-Control-Right> <Meta-b> <Meta-f>} {
            set out {}
            for {set p 1.0} {1} {set p [.t index "$p + 1c"]} {
                .t mark set insert $p
                event generate .t $ev
                lappend out [.t index insert]
                if {[.t compare "$p + 1c" == $p] || [.t compare "$p + 1c" == end]} break
            }
            lappend lines "$ev [list [string map [list \n | \t T \u00e9 E \u6f22 K { } _S_] $s]] $what: $out"
        }
    }
    destroy .t
    join $lines \n
}
if {![info exists word_keys_test]} {puts [word_keys 40]; exit}
