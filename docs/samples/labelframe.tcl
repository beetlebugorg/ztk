# The sample of labelframe on its reference page and in the search (tools/samples.tcl).
# size: 240x150
labelframe .f -text "Page" -padx 10 -pady 6
radiobutton .f.a -text "Portrait" -variable ::o -value p
radiobutton .f.b -text "Landscape" -variable ::o -value l
set ::o p
pack .f.a .f.b -anchor w
pack .f -padx 16 -pady 16 -fill both -expand 1
