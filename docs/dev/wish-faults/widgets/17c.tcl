package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
menu .m -tearoff 0; menu .m.s -tearoff 0; .m.s add command -label s1; .m add command -label d;  .m add cascade -label c -menu .m.s; .m add command -label e
.m post 50 50; update; .m postcascade 1; update; T {winfo ismapped .m.s}
.m delete 0; update; T {winfo ismapped .m.s}
.m unpost; update; T {winfo ismapped .m.s}
.m post 50 50; update; .m postcascade 0; update; .m insert 0 command -label new; update; T {winfo ismapped .m.s}
.m unpost; update; T {winfo ismapped .m.s}
.m post 50 50; update; .m postcascade 1; update; .m delete 0 end; update; T {winfo ismapped .m.s}
update
puts END
exit
