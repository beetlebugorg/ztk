frame .c; frame .c.k -width 5 -height 5; pack .c.k; pack .c; update
foreach w {.c .c.k} {bind $w <Unmap> {puts "unmap %W"; wm manage .c; puts "nested done"}}
wm manage .c; update; puts [wm stackorder .]; destroy .c; puts [wm stackorder .]; update; toplevel .x; update; puts [wm stackorder .]
for {set i 0} {$i<50} {incr i} {frame .p$i}; update; puts END; exit
