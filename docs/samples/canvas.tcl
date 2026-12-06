# The sample of canvas on its reference page and in the search (tools/samples.tcl).
# size: 280x180
canvas .c -width 256 -height 156 -background white -highlightthickness 0
.c create rectangle 12 14 92 74 -fill #93c5fd -outline #2563eb -width 2
.c create oval 110 16 170 76 -fill #fde68a -outline #b45309 -width 2
.c create line 16 140 80 100 140 130 240 92 -fill #16a34a -width 3 -smooth 1
.c create polygon 190 20 240 70 190 70 -fill #fca5a5 -outline #dc2626
.c create text 128 110 -text "Canvas items" -fill #111827
pack .c -padx 12 -pady 12
