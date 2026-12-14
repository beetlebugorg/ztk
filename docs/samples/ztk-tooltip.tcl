# The sample of ztk::tooltip on its reference page and in the search (tools/samples.tcl).
# size: 260x130
# wait: 1500
button .save -text Save
pack .save -anchor nw -padx 24 -pady 20
ztk::tooltip .save "Saves the document"
update
ztk::inject . motion [expr {[winfo x .save] + 12}] [expr {[winfo y .save] + 10}]
