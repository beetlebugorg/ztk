text .t -undo 1; pack .t; .t insert 1.0 "ab\ncd"
frame .f; .t window create 1.0 -window .f
.t edit undo
puts [list [.t get 1.0 end]]; exit
