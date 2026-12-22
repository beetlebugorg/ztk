source pre.tcl
proc S {args} {update; foreach w $args {puts "  $w [winfo geometry $w] m[winfo ismapped $w] v[winfo viewable $w]"}}
proc mk {} {R; frame .b -width 40 -height 40; frame .a -width 30 -height 30; frame .a.x -width 10 -height 10}
foreach mg {{pack -side left} grid {place -x 3 -y 3}} {
puts "== $mg"
mk; [lindex $mg 0] .a.x {*}[lrange $mg 1 end]; [lindex $mg 0] .a -in .b {*}[lrange $mg 1 end]; S .a .a.x; [lindex $mg 0] .b {*}[lrange $mg 1 end]; S .b .a .a.x
}
puts "== 2: with ipadx change"
mk; pack .a.x; pack .a; S .a .a.x; pack .a -in .b -ipadx 13; S .a .a.x; pack .b; S .b .a .a.x
puts "== 3 no ipadx"
mk; pack .a.x; pack .a; S .a .a.x; pack .a -in .b; S .a .a.x; pack .b; S .b .a .a.x
puts "== 4 plain forget and back"
mk; pack .a.x; pack .a; S .a .a.x; pack forget .a; S .a .a.x; pack .a -ipadx 13; S .a .a.x
puts "== 5 expand"
mk; pack .a.x; pack .a -in .b;pack .b; S .a .a.x; pack forget .b; S .a .a.x; pack .a -in .b -ipadx 5; S .a .a.x; pack .b; S .a .a.x
exit
