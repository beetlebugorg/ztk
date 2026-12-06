# The sample of ttk-spinbox on its reference page and in the search (tools/samples.tcl).
# size: 220x110
ttk::spinbox .s -from 1 -to 100 -width 10
.s set 42
pack .s -padx 16 -pady 40
focus .s
.s selection range 0 2
.s icursor 2
