package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::treeview .t; pack .t
foreach i {a b c d e f} {.t insert {} end -id $i -text $i}
update; focus -force .t; update
set tm 1000
proc click {i {mod {}}} {lassign [.t bbox $i] x y w h; set o [list -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr ::tm 5000]]
 event generate .t <${mod}ButtonPress-1> {*}$o; event generate .t <${mod}ButtonRelease-1> {*}$o; update; puts "$mod$i sel [.t selection] focus [.t focus]"}
click c
click e Shift-
event generate .t <Down>; update; puts "Down [.t selection] [.t focus]"
click b
click d Control-
click f Control-
click d Control-
update
puts END
exit
