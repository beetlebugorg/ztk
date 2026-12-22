package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::notebook .n; pack .n; foreach i {a b} {.n add [frame .n.$i -width 50 -height 50] -text $i}; update
T {pack .n.a}; T {.n tabs}; T {winfo manager .n.a}; T {.n select}; update; T {winfo ismapped .n.a}
T {grid .n.b}; T {.n tabs}
ttk::notebook .o; frame .o.z; .o add .o.z; T {place .o.z -x 0}; T {.o tabs}; T {winfo manager .o.z}
ttk::panedwindow .p; pack .p; .p add [frame .p.a]; T {pack .p.a}; T {.p panes}
panedwindow .q; pack .q; .q add [frame .q.a]; T {pack .q.a}; T {.q panes}
frame .f1; frame .f1.x; pack .f1.x; T {grid .f1.x}
update
puts END
exit
