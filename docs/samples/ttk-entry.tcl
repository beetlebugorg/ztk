# The sample of ttk-entry on its reference page and in the search (tools/samples.tcl).
# size: 260x110
ttk::entry .e -width 24
tk accessible set_acc_name .e "Sample text"
.e insert end "The quick brown fox"
pack .e -padx 16 -pady 40
focus .e
.e selection range 4 9
.e icursor 9
