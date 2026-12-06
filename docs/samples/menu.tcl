# The sample of menu on its reference page and in the search (tools/samples.tcl).
# size: 260x220
menu .m -tearoff 0
.m add command -label "Open" -accelerator Ctrl+O
.m add command -label "Save" -accelerator Ctrl+S
.m add checkbutton -label "Wrap lines" -variable ::wrap
set ::wrap 1
.m add separator
menu .m.r -tearoff 0
.m.r add command -label "notes.txt"
.m add cascade -label "Recent" -menu .m.r
.m add command -label "Quit" -state disabled
update; update
.m post [expr {[winfo rootx .] + 16}] [expr {[winfo rooty .] + 12}]
