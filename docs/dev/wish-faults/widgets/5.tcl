package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
set v {}
listbox .l -listvariable v; pack .l
trace add variable v write {apply {args {set ::v [lsort $::v]}}}
foreach x {c a b} {.l insert end $x}
T {set v}
T {.l get 0 end}
T {.l delete 0}
T {set v}
T {.l get 0 end}
update
T {.l get 0 end}
# a trace that sets a constant
set w {}
listbox .m -listvariable w; pack .m
trace add variable w write {apply {args {set ::w {p q}}}}
T {.m insert end z}
T {list $w [.m get 0 end] [.m size]}
update
puts END
exit
