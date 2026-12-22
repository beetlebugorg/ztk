labelframe .l -text hello -width 100 -height 50; frame .l.a -width 20 -height 20; pack .l.a; pack .l; update
wm manage .l; update; puts [winfo geometry .l]; .l configure -text foo; update; puts [.l cget -text]
.l configure -labelwidget [label .l.w -text z]; update; destroy .l.w; update; wm forget .l; pack .l; update; .l configure -text q; update; wm manage .l; destroy .l; update; puts ok
frame .b; bind .b <Destroy> {catch {wm manage .b} m; puts "in destroy: $m"}; destroy .b; update
toplevel .t; update; wm forget .t; bind .t <Destroy> {catch {wm manage .t} m; puts "in destroy: $m"}; destroy .t; update
toplevel .t; bind .t <Destroy> {catch {wm forget .t} m; puts "in destroy: $m"}; destroy .t; update
frame .c; pack .c; update; bind .c <Unmap> {catch {destroy .c}}; catch {wm manage .c} m; puts $m; update
frame .c; pack .c; update; bind .c <Unmap> {wm manage .c}; catch {wm manage .c} m; puts "nested $m"; update; destroy .c; update
for {set i 0} {$i<200} {incr i} {toplevel .q$i; labelframe .p$i -text $i}; update
puts END; exit
