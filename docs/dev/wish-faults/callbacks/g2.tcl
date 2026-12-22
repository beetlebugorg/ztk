toplevel .t -width 100 -height 100; update; bind .t <Motion> {destroy .t}
event generate .t <Motion> -warp 1 -x 5 -y 5; update
puts alive
