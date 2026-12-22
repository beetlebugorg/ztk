package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
menu .m -tearoff 0; foreach l {a b c} {.m add command -label $l}
T {.m insert @0 command -label X}; T {.m insert @9999 command -label Y}; T {.m insert b command -label Z}
.m activate 1; T {.m insert active command -label W}
set o {}; for {set i 0} {$i<=[.m index end]} {incr i} {lappend o [.m entrycget $i -label]}; puts $o
menu .e -tearoff 0; foreach ix {0 5 active none end last} {T [list .e insert $ix command -label $ix]}; T {.e index end}
update
puts END
exit
