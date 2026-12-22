package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
if {[info patchlevel] < 9} {exit}
ttk::treeview .t; pack .t; foreach i {a b c} {.t insert {} end -id $i -text $i}; .t insert a end -id k; .t item a -open 1
update; focus -force .t; update
foreach k {Up Down Right Left Shift-Up Shift-Down Control-Up Control-Down Control-Home Control-End Shift-Home Shift-End Next Prior} {.t focus {}; .t selection set {}; event generate .t <$k>; update; puts "$k sel=[.t selection] focus=[.t focus]"}
update
puts END
exit
