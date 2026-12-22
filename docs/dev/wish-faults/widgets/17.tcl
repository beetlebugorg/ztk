package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
menu .m -tearoff 0; menu .m.s -tearoff 0; .m.s add command -label s1; .m add cascade -label c -menu .m.s; .m add command -label d
update; .m post 50 50; update; T {winfo ismapped .m}
.m postcascade 0; update; T {winfo ismapped .m.s}
.m delete 0; update; T {winfo ismapped .m.s}; T {winfo ismapped .m}
.m unpost; update; T {winfo ismapped .m.s}; T {winfo ismapped .m}
update
puts END
exit
