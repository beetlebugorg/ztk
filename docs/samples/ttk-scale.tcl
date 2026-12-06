# The sample of ttk-scale on its reference page and in the search (tools/samples.tcl).
# size: 240x100
ttk::scale .s -from 0 -to 100 -length 200
.s set 40
ttk::scale .t -from 0 -to 100 -length 200
.t set 70
.t state disabled
pack .s .t -padx 16 -pady 12
