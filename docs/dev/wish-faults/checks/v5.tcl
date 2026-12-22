pack [frame .k -width 50 -height 50]; update; focus -force .k; update; set d 0; bind .k <Double-Key> {incr d}
event generate .k <Key-h>; event generate .k <Key-i>; puts "f8b double=$d"
frame .c; pack .c; update; bind .c <Unmap> {wm manage .c}; wm manage .c; update; puts "m3 [wm stackorder .]"
flush stdout
