ttk::treeview .t -height 5; pack .t
.t insert {} end -id A -text itemA -tags ta
.t insert {} end -id B -text itemB -tags tb
.t tag bind ta <Leave> {puts leaveA; %W delete B}
.t tag bind tb <Enter> {puts enterB}
update
lassign [.t bbox A] x y w h
event generate .t <Motion> -x [expr $x+5] -y [expr $y+5]
event generate .t <Motion> -x [expr $x+5] -y [expr $y+$h+5]
update
puts done
event generate .t <Motion> -x [expr $x+5] -y [expr $y+5]
update
