# The sample of ttk-separator on its reference page and in the search (tools/samples.tcl).
# size: 220x110
ttk::label .a -text "Above"
ttk::separator .s -orient horizontal
ttk::label .b -text "Below"
pack .a -pady {20 6}
pack .s -fill x -padx 16
pack .b -pady 6
