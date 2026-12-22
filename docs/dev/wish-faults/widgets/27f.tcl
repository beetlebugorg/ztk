package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::treeview .t -height 4; pack .t
.t insert {} end -id p; .t insert p end -id q; .t insert q end -id r; .t item p -open 0
T {.t see r}; T {list [.t item p -open] [.t item q -open]}
.t item p -open 0; .t item q -open 0; .t detach q; T {.t see r}; T {list [.t item p -open] [.t item q -open]}
update
puts END
exit
