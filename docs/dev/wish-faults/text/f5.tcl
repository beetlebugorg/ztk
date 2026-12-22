text .t -undo 1; pack .t; .t insert 1.0 abc; .t configure -state disabled
.t edit undo; puts [list [.t get 1.0 end-1c]]; catch {.t edit redo}; exit
