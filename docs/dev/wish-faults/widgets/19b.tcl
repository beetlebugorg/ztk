package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
menu .m -tearoff 0; .m add checkbutton -label l -variable a(1); T {info exists a(1)}
.m entryconfigure 0 -offvalue zz -variable q; T {set q}
.m entryconfigure 0 -label other; T {set q}
set k 5; .m entryconfigure 0 -variable k; T {set k}
.m add radiobutton -label R; T {.m entrycget 1 -variable}; T {.m entrycget 1 -value}
T {info exists selectedButton}; T {set selectedButton}
unset q; .m entryconfigure 0 -variable q; T {set q}; unset k; T {info exists k}; unset q; T {info exists q}
.m add radiobutton -label R2 -variable rr; unset -nocomplain rr; T {info exists rr}
trace add variable t1 write {error boom;list}; T {.m entryconfigure 0 -variable t1}; T {.m add radiobutton -label z -variable t1 -value 3}; T {.m index end}
update
puts END
exit
