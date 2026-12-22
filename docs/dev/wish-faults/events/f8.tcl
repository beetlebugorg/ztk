frame .a; pack .a; bind .a gg {puts "f8 gg"}; update; focus -force .a; update
for {set i 1} {$i<=6} {incr i} {puts "f8 g$i"; event generate .a <g>; event generate .a <KeyRelease-g>}
bind .a <Double-Key> {puts "f9 Double-Key %K"}; event generate .a <x>; event generate .a <KeyRelease-x>;  event generate .a <y>
exit
