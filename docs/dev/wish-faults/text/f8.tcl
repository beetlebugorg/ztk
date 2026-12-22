text .t -undo 1; pack .t
.t insert 1.0 abc; .t edit undo; puts "undo to the start: [.t edit modified]"
.t edit reset; frame .f; .t edit modified 0; .t window create 1.0 -window .f; puts "window: [.t edit modified]"; exit
