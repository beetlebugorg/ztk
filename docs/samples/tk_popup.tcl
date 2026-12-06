# The sample of tk_popup on its reference page and in the search (tools/samples.tcl).
# size: 260x200
label .l -text "Right-click here" -relief groove -padx 20 -pady 10
place .l -x 16 -y 12
menu .m -tearoff 0
foreach l {Cut Copy Paste} { .m add command -label $l }
.m add separator
.m add command -label "Select all"
update; update
tk_popup .m [expr {[winfo rootx .] + 60}] [expr {[winfo rooty .] + 40}]
