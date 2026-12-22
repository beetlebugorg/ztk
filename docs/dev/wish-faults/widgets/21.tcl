package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
menu .m -tearoff 0; menu .m.s -tearoff 0
T {.m add cascade -label x -menu .m}; T {.m index end}
.m add cascade -label s -menu .m.s; T {.m.s add cascade -label back -menu .m}; T {.m.s index end}
menu .k -tearoff 0; .k add command -label a
T {.k entryconfigure 0 -label b}; .k add cascade -label c; T {.k entryconfigure 1 -menu .k}; T {.k entrycget 1 -menu}
foreach ix {none active bogus {} -1 last} {T [list .k insert $ix command -label q$ix]; T {.k index end}}
T {.k delete none}; T {.k entrycget none -label}; T {.k entrycget active -label}; T {.k type active}
menu .p; .p add cascade -label z -menu .p.q; T {menu .p.q}; T {.p.q add cascade -label z -menu .p}
update
puts END
exit
