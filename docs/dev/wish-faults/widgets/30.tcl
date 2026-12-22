package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::notebook .n
T {.n index 0}; T {.n index end}; T {.n select 0}; T {.n tab 0}; T {.n forget 0}; T {.n hide 0}; T {.n insert 3 .n.a}; T {.n tab end}; T {.n select end}
.n add [frame .n.a]; T {.n tab .n.a -state bad}; T {.n tab 0 -sticky q}; T {.n tab 0 -compound q}; T {.n tab 0 -state {}}; T {.n tab 1 -text}; T {.n index 1}; T {.n forget 1}; T {.n select 1}; T {.n select end}; T {.n insert 5 .n.a}; T {.n insert 0 .n.zz}; T {.n tab bogus}; T {.n add .n.a -state bad}; T {.n tab -1}
ttk::button .b; T {.b configure -state bad}; T {.b configure -default bad}; label .l; T {.l configure -state bad}; entry .e; T {.e configure -state bad}; button .q; T {.q configure -state bad}
menu .m; T {.m add command -state bad}
update
puts END
exit
