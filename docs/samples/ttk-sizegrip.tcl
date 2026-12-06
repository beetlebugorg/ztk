# The sample of ttk-sizegrip on its reference page and in the search (tools/samples.tcl).
# size: 220x110
ttk::frame .f
ttk::label .f.l -text "Drag the corner to resize."
ttk::sizegrip .f.g
pack .f.l -side left -padx 12
pack .f.g -side right -anchor se
pack .f -side bottom -fill x
