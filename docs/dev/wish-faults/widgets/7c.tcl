package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
if {[catch {ttk::treeview .t -columns {x y} -selecttype cell}]} {puts no; exit}
pack .t; foreach i {a b c d} {.t insert {} end -id $i -text $i -values {1 2}}
update; focus -force .t; update; bind .t <<TreeviewFocus>> {puts " F"}
set tm 1000
proc click {i c {mod {}}} {lassign [.t bbox $i $c] x y w h; set o [list -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr ::tm 5000]]
 event generate .t <${mod}ButtonPress-1> {*}$o; event generate .t <${mod}ButtonRelease-1> {*}$o; update; puts "$mod$i $c sel [.t cellselection] cf [.t cellfocus]"}
click a x; click c y Shift-; event generate .t <Down>; update; puts "Down [.t cellselection] cf [.t cellfocus]"
click a x; click b y Control-; click b y Control-
foreach k {End Shift-Home Shift-Left} {event generate .t <$k>; update; puts "$k [.t cellselection] cf [.t cellfocus]"}
update
puts END
exit
