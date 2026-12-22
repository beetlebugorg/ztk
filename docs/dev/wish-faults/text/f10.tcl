text .t; pack .t; .t insert 1.0 "ab"; frame .f; .t window create 1.1 -window .f; .t insert end " cd"
puts "[.t index {1.0 wordend}] [.t index {1.2 wordstart}] [.t index {1.0 display wordend}]"
.t delete 1.0 end; .t insert 1.0 abcdef; .t tag add a 1.4 1.2 1.0 1.1; puts "[.t tag ranges a]"
puts [catch {.t search -overlap -- a 1.0} m],$m
.t mark set insert 1.3; .t replace 1.2 1.5 LONGER; puts "insert [.t index insert]"
.t configure -maxundo 0 -undo 1; .t edit reset; foreach c {a b c} {.t insert end $c; .t edit separator}; .t configure -maxundo 1; set n 0; while {![catch {.t edit undo}]} {incr n}; puts "undos $n"
.t edit reset; .t insert 1.0 P; catch {.t edit redo}; .t insert 1.0 R; .t edit undo; puts "after redo+undo [.t get 1.0 1.2]"
.t delete 1.0 end; .t insert 1.0 ""  zz; puts [.t tag names]
exit
