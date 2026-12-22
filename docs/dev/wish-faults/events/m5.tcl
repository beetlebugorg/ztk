bind all <Destroy> {catch {wm manage .b} m; puts "%W $m|[wm stackorder .]"}
bind all <Unmap> {wm geometry . 83x225}
menubutton .a; frame .b; canvas .a.c; place .b -x 3 ; frame .b.d; pack .b.d; toplevel .t; update; destroy .a .b .t
puts [wm stackorder .]
update; for {set i 0} {$i<30} {incr i} {frame .p$i}; toplevel .z; update
puts "[wm stackorder .] END"; exit
