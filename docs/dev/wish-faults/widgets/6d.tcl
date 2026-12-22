package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
if {[info patchlevel] < 9} {exit}
ttk::treeview .t -columns {x y}; pack .t; foreach i {a b c d e f g h} {.t insert {} end -id $i -text $i}
update; focus -force .t; update
proc k {args} {foreach k $args {event generate .t <$k>; update; puts "$k sel [.t selection] focus [.t focus] anchor [.t selection anchor]"}}
.t focus b; .t selection set b; puts "anchor [.t selection anchor]"
k Shift-Down Shift-Down Shift-Down
puts "focus f by script"; .t focus f; k Shift-Down Shift-Down
puts "selection set d by script"; .t selection set d; k Shift-Down Shift-Up
puts "both a"; .t focus a; .t selection set a; k Shift-Down Shift-Down
puts "anchor h by script"; .t selection anchor h; k Shift-Up Shift-Up
puts "plain"; k Up Shift-Down Shift-Down Shift-Up Shift-Up Shift-Up Control-Down Shift-End Shift-Up Shift-Home Shift-Down
puts "click"; lassign [.t bbox c] x y w h; event generate .t <1> -x [expr {$x+2+30}] -y [expr {$y+4}] ; event generate .t <ButtonRelease-1>; k Shift-Down Shift-Down
lassign [.t bbox g] x y w h; event generate .t <Shift-1> -x [expr {$x+2+30}] -y [expr {$y+4}] ; event generate .t <ButtonRelease-1>; k Shift-Down Shift-Up Shift-Up
update
puts END
exit
