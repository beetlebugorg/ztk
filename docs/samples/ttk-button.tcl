# The sample of ttk-button on its reference page and in the search (tools/samples.tcl).
# size: 260x120
ttk::button .b -text "Save" -default active
ttk::button .c -text "Cancel"
ttk::button .d -text "Delete"
.d state disabled
pack .b .c .d -side left -padx 6 -pady 40
