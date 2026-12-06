# The sample of checkbutton on its reference page and in the search (tools/samples.tcl).
# size: 220x130
set ::wrap 1; set ::ruler 0; set ::dim 1
checkbutton .a -text "Wrap lines" -variable ::wrap
checkbutton .b -text "Show the ruler" -variable ::ruler
checkbutton .c -text "Locked" -variable ::dim -state disabled
pack .a .b .c -anchor w -padx 16 -pady 4
