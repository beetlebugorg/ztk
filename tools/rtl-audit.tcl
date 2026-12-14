# The audit of text from right to left in each widget (ztk#2390).
# Each widget shows a Hebrew string, an Arabic string, and a mixed
# string with numbers and Latin words. The script writes a picture of
# each into OUT, and for the widgets with an index it prints the index
# of a click at five places from left to right, and the left edge of
# the box of the characters 0, 1, and 2.
# Use: ztk --headless --allow file,channels tools/rtl-audit.tcl OUT
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set out [lindex $argv 0]
file mkdir $out
set strings [list he "שלום עולם" ar "مرحبا بالعالم" mix "abc שלום 123 עולם def"]
wm geometry . 420x300
option add *font {{DejaVu Sans} 10}

proc shot {w name} {
    set f [open [file join $::out $name.png] wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot $w]]
    close $f
}

proc clicks {w} {
    update
    set wd [winfo width $w]
    set o {}
    foreach f {0.05 0.25 0.5 0.75 0.95} {
        lappend o [$w index @[expr {int($wd * $f)}]]
    }
    set b {}
    foreach i {0 1 2} { lappend b [lindex [$w bbox $i] 0] }
    return "clicks $o, boxes $b"
}

foreach {key s} $strings {
    foreach {cls make} {
        label {label .w -text $s}
        button {button .w -text $s}
        checkbutton {checkbutton .w -text $s}
        radiobutton {radiobutton .w -text $s}
        menubutton {menubutton .w -text $s}
        message {message .w -text "$s $s $s" -width 120}
        ttk_label {ttk::label .w -text $s}
        ttk_button {ttk::button .w -text $s}
        listbox {listbox .w; .w insert end $s $s}
        entry {entry .w; .w insert 0 $s}
        spinbox {spinbox .w; .w insert 0 $s}
        ttk_entry {ttk::entry .w; .w insert 0 $s}
        ttk_combobox {ttk::combobox .w; .w insert 0 $s}
        ttk_spinbox {ttk::spinbox .w; .w insert 0 $s}
        ttk_notebook {ttk::notebook .w; .w add [frame .w.a] -text $s; .w add [frame .w.b] -text abc}
        ttk_treeview {ttk::treeview .w -columns c; .w heading #0 -text $s; .w heading c -text $s; .w insert {} end -text $s -values [list $s]}
        canvas {canvas .w -width 300 -height 120 -background white; .w create text 150 20 -text $s; .w create text 150 60 -text $s -angle 30; .w create text 150 100 -text "$s\n$s abc" -justify right}
    } {
        eval $make
        pack .w -fill x
        update
        shot .w $cls-$key
        set line "$cls $key"
        if {$cls in {entry spinbox ttk_entry ttk_combobox ttk_spinbox}} {
            append line ": [clicks .w]"
        }
        if {$cls eq "canvas"} {
            set bb [.w bbox 1]
            set o {}
            foreach f {0.05 0.25 0.5 0.75 0.95} {
                set x [expr {int([lindex $bb 0] + ([lindex $bb 2] - [lindex $bb 0]) * $f)}]
                lappend o [.w index 1 @$x,20]
            }
            append line ": clicks $o"
        }
        if {$cls eq "listbox"} {
            append line ": [.w get 0]"
        }
        puts $line
        destroy .w
    }
    menu .m -tearoff 0
    .m add command -label $s
    .m add checkbutton -label $s
    .m post 0 0
    update
    shot .m menu-$key
    .m unpost
    destroy .m
    wm title . $s
    puts "title $key: [wm title .]"
}
exit
