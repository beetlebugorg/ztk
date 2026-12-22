text .t -undo 1; pack .t; frame .f; .t window create 1.0 -window .f; .t insert end "\n\n"; .t delete 1.0 end; .t edit undo; .t edit undo; puts ok
flush stdout
