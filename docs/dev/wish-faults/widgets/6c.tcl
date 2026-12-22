package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::treeview .t; pack .t; foreach i {a b c d e f} {.t insert {} end -id $i -text $i}
update; focus -force .t; update; .t focus c; .t selection set c; update
foreach k {Shift-Down Shift-Down Shift-Up Shift-Up Shift-Up Shift-Up Down Shift-Up} {event generate .t <$k>; update; puts "$k sel [.t selection] focus [.t focus]"}
.t focus b; .t selection set b; event generate .t <Shift-Down>; event generate .t <Shift-Down>; .t selection set e; .t focus e; event generate .t <Shift-Down>; update; puts [.t selection]
update
puts END
exit
