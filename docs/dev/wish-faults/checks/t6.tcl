text .t -undo 1; .t insert 1.0 abc; .t configure -state disabled; .t edit undo; puts "t6 [.t get 1.0 end-1c]"
text .u -undo 1; .u insert 1.0 abc; .u edit undo; puts "t8 mod=[.u edit modified]"
flush stdout
