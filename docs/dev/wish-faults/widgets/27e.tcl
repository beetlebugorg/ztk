package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::notebook .n; foreach i {a b} {.n add [frame .n.$i] -text $i}
foreach x {end end-1 end-2 0+1 1-1 current current+1 end+1 5} {T ".n index $x"}
T {.n tab end-1 -text}
T {.n insert end-1 .n.a}; T {.n tabs}
update
puts END
exit
