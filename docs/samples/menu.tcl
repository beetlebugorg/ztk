# The sample of menu on its reference page and in the search (tools/samples.tcl).
# size: 260x220
# A click on an entry closes the menu, as in Tk. On the live sample of
# the page each entry then shows the menu again, so the reader can go on.
proc show {} { .m post [expr {[winfo rootx .] + 16}] [expr {[winfo rooty .] + 12}] }
proc again {} { after 300 show }
menu .m -tearoff 0
.m add command -label "Open" -accelerator Ctrl+O -command again
.m add command -label "Save" -accelerator Ctrl+S -command again
.m add checkbutton -label "Wrap lines" -variable ::wrap -command again
set ::wrap 1
.m add separator
menu .m.r -tearoff 0
.m.r add command -label "notes.txt" -command again
.m add cascade -label "Recent" -menu .m.r
.m add command -label "Quit" -state disabled
update; update
show
