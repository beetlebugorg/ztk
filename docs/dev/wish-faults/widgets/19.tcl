package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
menu .m -tearoff 0
.m add radiobutton -label r1 -variable r; T {info exists r}; T {set r}
.m add radiobutton -label r2 -variable r2 -value v2; T {info exists r2}
.m add checkbutton -label c1 -variable c1; T {info exists c1}; T {set c1}
.m add checkbutton -label c1b -variable c1b -offvalue off; T {set c1b}
.m entryconfigure 2 -variable c2; T {info exists c2}; T {set c2}
.m entryconfigure 0 -variable r9; T {info exists r9}
.m add checkbutton -label nov; T {info exists nov}
.m add radiobutton -label novr; T {info exists selectedButton}
radiobutton .rb -variable rbv; T {info exists rbv}
checkbutton .cb -variable cbv; T {info exists cbv}
.cb configure -variable cbv2; T {info exists cbv2}
update
puts END
exit
