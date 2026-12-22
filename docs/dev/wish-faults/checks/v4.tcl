pack [frame .k -width 50 -height 50]; update; focus -force .k; update; set n 0; bind .k gg {incr n}; bind .k <Double-Key> {puts "dbl %K"}
foreach i {1 2 3 4 5 6} {event generate .k <Key-g>}; puts "f8 gg=$n"
flush stdout
