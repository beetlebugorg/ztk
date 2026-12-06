# The sample of panedwindow on its reference page and in the search (tools/samples.tcl).
# size: 280x150
panedwindow .p -orient horizontal -showhandle 1 -sashrelief raised
label .p.a -text "Files" -background #dbeafe
label .p.b -text "Editor" -background #f3f4f6
.p add .p.a -width 90
.p add .p.b
pack .p -fill both -expand 1 -padx 12 -pady 12
