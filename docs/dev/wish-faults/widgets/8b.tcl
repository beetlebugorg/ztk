package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::treeview .t; pack .t
.t insert {} end -id a -text a; .t insert {} end -id p -text p; .t insert p end -id k -text k; .t item a -open 1
bind .t <<TreeviewOpen>> {puts "OPEN [.t focus]"}; bind .t <<TreeviewClose>> {puts "CLOSE [.t focus]"}
update; focus -force .t; update
.t focus a; foreach k {Return Left Right space} {event generate .t <$k>; update; T {.t item a -open}}
set tm 1000
foreach {i mod} {p {} p Shift- p Control-} {lassign [.t bbox $i] x y w h; .t item p -open 0; incr tm 9000
 foreach n {1 2} {event generate .t <${mod}ButtonPress-1> -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr tm 40]; event generate .t <${mod}ButtonRelease-1> -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr tm 10]}
 update; puts "dbl $mod open [.t item p -open] sel [.t selection]"}
update
puts END
exit
