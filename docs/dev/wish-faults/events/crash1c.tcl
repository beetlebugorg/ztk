frame .b -width 40 -height 40
frame .b.k -width 9 -height 9
pack .b.k; pack .b; update
bind .b <Unmap> {wm manage .b; wm forget .b; pack .b}
wm manage .b
update
destroy .b
for {set i 0} {$i < 50} {incr i} {frame .x$i; pack .x$i}
update
puts [winfo children .]
puts OK
exit
