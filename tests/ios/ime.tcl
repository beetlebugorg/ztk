# The app of tests/ios-ime.sh: an entry and a text widget. Each half
# second it prints the text and the cursor of the widget with the focus,
# with \n for a new line, and the box of the cursor in the window, which
# the test reads. A tap on a widget gives it the focus.
entry .e -font {TkDefaultFont 20}
text .t -font {TkDefaultFont 20} -height 3
pack .e -fill x -padx 20 -pady {80 20}
pack .t -fill x -padx 20
focus .e
proc tick {} {
    set w [focus]
    if {$w eq ".e"} {
        set s "entry {[.e get]} cursor [.e index insert]"
    } elseif {$w eq ".t"} {
        set s "text {[string map {\n \\n} [.t get 1.0 end-1c]]} cursor [.t index insert]"
    } else {
        set s "none"
    }
    if {$w ne "" && [set b [$w bbox insert]] ne ""} {
        lassign $b x y bw bh
        append s " caret [expr {[winfo x $w] + $x}] [expr {[winfo y $w] + $y}] $bh"
    }
    puts "ime: $s"
    flush stdout
    after 500 tick
}
tick
