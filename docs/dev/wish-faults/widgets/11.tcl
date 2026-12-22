package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
proc mk {} {destroy .t; ttk::treeview .t; foreach i {a b c d e} {.t insert {} end -id $i}}
foreach {it ix} {a 0 a 1 a 2 a 3 a 4 a end b 3 c 0 c 2 c 3 c 1 e 1 e 4 a 9} {mk; .t move $it {} $ix; puts "$it $ix: [.t children {}]"}
update
puts END
exit
