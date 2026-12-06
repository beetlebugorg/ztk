# The sample of button on its reference page and in the search (tools/samples.tcl).
# size: 240x120
button .b -text "Save" -default active
button .c -text "Cancel"
button .d -text "Delete" -state disabled
pack .b .c .d -side left -padx 6 -pady 40
