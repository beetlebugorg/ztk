package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::treeview .t -height 4; pack .t
.t insert {} end -id p; .t insert p end -id q; .t insert q end -id r
.t detach p; update
T {.t see r}; T {.t item p -open}; T {.t item q -open}
.t move p {} 0; T {.t see r}; T {.t item p -open}; T {.t item q -open}
update
puts END
exit
