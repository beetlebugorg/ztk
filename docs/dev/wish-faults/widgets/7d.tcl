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
click d Shift-
.t selection set {}; .t focus b; click e Shift-
click a; .t focus c; click e Shift-
click a; click c Control-; click f Shift-
update
puts END
exit
