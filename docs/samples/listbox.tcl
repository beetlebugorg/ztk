# The sample of listbox on its reference page and in the search (tools/samples.tcl).
# size: 220x170
listbox .l -height 6 -yscrollcommand {.s set}
scrollbar .s -command {.l yview}
.l insert end Apple Banana Cherry Date Elderberry Fig Grape Kiwi
.l selection set 1
.l activate 1
pack .s -side right -fill y -pady 12 -padx {0 12}
pack .l -side left -fill both -expand 1 -pady 12 -padx {12 0}
