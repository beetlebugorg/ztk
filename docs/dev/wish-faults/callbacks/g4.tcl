toplevel .t -width 100 -height 100; button .t.b; pack .t.b; update; bind .t.b <Motion> {destroy .t}
event generate .t.b <Motion> -warp 1 -x 5 -y 5; update
puts alive
