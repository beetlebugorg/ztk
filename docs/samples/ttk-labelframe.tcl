# The sample of ttk-labelframe on its reference page and in the search (tools/samples.tcl).
# size: 240x150
ttk::labelframe .f -text "Page" -padding 8
ttk::radiobutton .f.a -text "Portrait" -variable ::o -value p
ttk::radiobutton .f.b -text "Landscape" -variable ::o -value l
set ::o p
pack .f.a .f.b -anchor w
pack .f -padx 16 -pady 16 -fill both -expand 1
