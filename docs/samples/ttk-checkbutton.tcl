# The sample of ttk-checkbutton on its reference page and in the search (tools/samples.tcl).
# size: 220x130
set ::wrap 1; set ::ruler 0; set ::dim 1
ttk::checkbutton .a -text "Wrap lines" -variable ::wrap
ttk::checkbutton .b -text "Show the ruler" -variable ::ruler
ttk::checkbutton .c -text "Locked" -variable ::dim
.c state disabled
pack .a .b .c -anchor w -padx 16 -pady 4
