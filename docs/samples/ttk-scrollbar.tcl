# The sample of ttk-scrollbar on its reference page and in the search (tools/samples.tcl).
# size: 200x170
listbox .l -height 7 -yscrollcommand {.s set} -borderwidth 0
ttk::scrollbar .s -command {.l yview}
for {set i 1} {$i <= 30} {incr i} { .l insert end "Row $i" }
.l yview moveto 0.2
pack .s -side right -fill y -pady 12 -padx {0 12}
pack .l -side left -fill both -expand 1 -pady 12 -padx {12 0}
update
.s set 0.2 0.43
