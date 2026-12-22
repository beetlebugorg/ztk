toplevel .t -width 100 -height 100; update; bind .t <Motion> {destroy .t}
event generate .t <Motion> -warp 1 -x 5 -y 5; update
toplevel .t -width 100 -height 100; button .t.b; pack .t.b; update; bind .t.b <Motion> {destroy .t}
event generate .t.b <Motion> -warp 1 -x 5 -y 5; update
toplevel .t; button .t.b; pack .t.b; update; bind .t.b <ButtonPress-1> {destroy .t}
event generate .t.b <ButtonPress-1> -warp 1 -x 5 -y 5; update
toplevel .t; button .t.b; pack .t.b; update; bind .t.b <<Q>> {destroy .t}
foreach w {head mark tail} {event generate .t.b <<Q>> -when $w}; update
puts end
