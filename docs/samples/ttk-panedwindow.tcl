# The sample of ttk-panedwindow on its reference page and in the search (tools/samples.tcl).
# size: 280x150
ttk::panedwindow .p -orient horizontal
ttk::label .p.a -text "Files" -anchor center -relief solid -borderwidth 1
ttk::label .p.b -text "Editor" -anchor center -relief solid -borderwidth 1
.p add .p.a -weight 1
.p add .p.b -weight 2
pack .p -fill both -expand 1 -padx 12 -pady 12
