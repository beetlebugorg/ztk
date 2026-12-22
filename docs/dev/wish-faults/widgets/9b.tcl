package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::treeview .t; pack .t
.t insert {} end -id p -open 1; foreach i {a b} {.t insert p end -id $i}; .t insert {} end -id q; .t insert q end -id r; .t insert {} end -id z
update; focus -force .t; update
foreach k {End Up Home Down Down Down Next Prior Down Right Right Left Left Control-End Control-Home Control-Down Shift-End Shift-Home} {event generate .t <$k>; update; puts "$k sel=[.t selection] focus=[.t focus]"}
update
puts END
exit
