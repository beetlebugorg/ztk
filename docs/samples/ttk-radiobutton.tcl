# The sample of ttk-radiobutton on its reference page and in the search (tools/samples.tcl).
# size: 220x130
set ::size medium
foreach v {small medium large} { ttk::radiobutton .$v -text [string totitle $v] -variable ::size -value $v }
.large state disabled
pack .small .medium .large -anchor w -padx 16 -pady 4
