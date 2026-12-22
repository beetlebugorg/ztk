toplevel .t; button .t.b; pack .t.b; update; bind .t.b <ButtonPress-1> {destroy .t}
event generate .t.b <ButtonPress-1>  -x 5 -y 5; update
toplevel .t; button .t.b; pack .t.b; update; bind .t.b <<Q>> {destroy .t}
foreach w {head mark tail} {event generate .t.b <<Q>> -when $w}; update
puts end

update; exit
