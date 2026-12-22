package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::treeview .t; pack .t
.t insert {} end -id a -text a; .t insert {} end -id p -text p; .t insert p end -id k -text k
bind .t <<TreeviewOpen>> {puts "OPEN [.t focus]"}; bind .t <<TreeviewClose>> {puts "CLOSE [.t focus]"}
update; focus -force .t; update
.t focus a; .t selection set a
foreach k {Return Return} {event generate .t <$k>; update; T {.t item a -open}}
.t focus p; .t selection set p
event generate .t <Return>; update; T {.t item p -open}
lassign [.t bbox a] x y w h
foreach n {1 2} {event generate .t <ButtonPress-1> -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [expr {9000+$n*50}]; event generate .t <ButtonRelease-1> -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [expr {9010+$n*50}]}
update; T {.t item a -open}
update
puts END
exit
