package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::notebook .n; foreach i {a b} {.n add [frame .n.$i] -text $i}
foreach ix {1 2 3 end end-1 end+1 current -1 2+0} {foreach s {index select "tab" "forget"} {if {$s eq "forget" && $ix in {1 end-1 current}} continue; T ".n $s $ix"}}
T {.n insert 2 .n.a}; T {.n insert 3 .n.a}; T {.n insert end .n.a}; T {.n tabs}
T {.n insert 2 [frame .n.c]}; T {.n tabs}
T {.n insert 4 [frame .n.d]}; T {.n tabs}
update
puts END
exit
