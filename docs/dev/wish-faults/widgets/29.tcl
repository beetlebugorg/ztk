package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::treeview .t; pack .t
.t insert {} end -id b -open 1; .t insert b end -id c; .t insert {} end -id z
bind .t <<TreeviewSelect>> {puts "S [%W selection]"}
.t selection set {b c}; update; .t focus c; puts del; .t delete b; update; puts "sel [.t selection]"
.t selection set z; update; puts del; .t delete z; update
.t insert {} end -id b -open 1; .t insert b end -id c; .t insert {} end -id z
puts second; .t selection set c; update; puts del; .t delete b; update; puts "sel [.t selection]"
.t insert {} end -id b -open 1; .t insert b end -id c
puts third; .t selection set {b c}; update; puts detach; .t detach b; update; puts "sel [.t selection]"
update
puts END
exit
