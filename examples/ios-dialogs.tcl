# The dialogs of Tk on iOS: tk_messageBox shows an alert of iOS, and
# tk_chooseColor the color picker of iOS. The script waits for the
# answer of each one, as on a desktop. docs/platforms/ios/features.md
# shows them. Run it in the iOS Simulator:
#
#   ztk --ios examples/ios-dialogs.tcl

wm title . Notes
ttk::frame .f -padding 16
ttk::label .f.title -text "Shopping list" -font {-size 20 -weight bold}
ttk::label .f.items -text "Apples\nBread\nMilk" -justify left
canvas .f.pen -width 40 -height 40 -highlightthickness 0 -background #3b82f6
ttk::button .f.color -text "Pen color" -command choose
ttk::button .f.delete -text "Delete" -command remove
pack .f.title .f.items -anchor w -pady 4
pack .f.pen .f.color .f.delete -anchor w -pady 6
pack .f -fill both -expand 1
# The window keeps its widgets out of the status bar and the bar of the
# home gesture.
bind . <<Insets>> {
    set i [tk insets .]
    pack configure .f -padx [list [dict get $i left] [dict get $i right]] \
        -pady [list [dict get $i top] [dict get $i bottom]]
}

proc choose {} {
    set c [tk_chooseColor -initialcolor [.f.pen cget -background] -title "Pen color"]
    if {$c ne ""} { .f.pen configure -background $c }
}

proc remove {} {
    set answer [tk_messageBox -type yesno -icon question -default no \
        -message "Delete the list?" -detail "The list leaves this phone."]
    if {$answer eq "yes"} { .f.items configure -text "" }
}
