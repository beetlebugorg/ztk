package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
if {[catch {ttk::treeview .t -columns {x y z} -selecttype cell}]} {puts "no cells"; exit}
pack .t
foreach i {a b c d e f} {.t insert {} end -id $i -text $i -values {1 2 3}}
update; focus -force .t; update
.t focus b; T {.t cellfocus {b x}}; T {.t cellselection set {{b x}}}; update
foreach k {Shift-Down Shift-Down Shift-Right Shift-Right} {event generate .t <$k>; update; puts "$k cells [.t cellselection] focus [.t focus]"}
update
puts END
exit
