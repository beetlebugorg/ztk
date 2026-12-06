# The sample of menubutton on its reference page and in the search (tools/samples.tcl).
# size: 240x220
menubutton .mb -text "Edit" -menu .mb.m -relief raised -indicatoron 1
menu .mb.m -tearoff 0
foreach l {Undo Redo} { .mb.m add command -label $l }
.mb.m add separator
foreach l {Cut Copy Paste} { .mb.m add command -label $l }
place .mb -x 16 -y 12
update; update
set x [expr {[winfo rootx .mb] - [winfo rootx .] + 16}]
set y [expr {[winfo rooty .mb] - [winfo rooty .] + 8}]
ztk::inject . motion $x $y; ztk::inject . press 1 $x $y; ztk::inject . release 1 $x $y
