package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
menu .a -tearoff 0; menu .b -tearoff 0; menu .c -tearoff 0
T {.a add cascade -menu .b}; T {.b add cascade -menu .c}; T {.c add cascade -menu .a}; T {.c index end}
T {.c add cascade -menu .c}; T {.c insert 0 cascade -menu .b}
menu .d -tearoff 0; T {.d add cascade -menu .late}; T {menu .late -tearoff 0}; T {.late add cascade -menu .d}
T {.late add command -label ok}
update
puts END
exit
