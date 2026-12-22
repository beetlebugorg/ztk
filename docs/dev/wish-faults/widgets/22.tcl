package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
proc nb args {destroy .n; ttk::notebook .n; pack .n; foreach i {a b c d} {.n add [frame .n.$i -width 50 -height 50] -text $i}; update}
proc st {} {set o {}; foreach t [.n tabs] {lappend o [string index $t end]:[.n tab $t -state]}; puts "  sel=[.n select] $o"}
nb; .n select 1; .n tab 1 -state disabled; st; update; st
nb; .n select 3; .n tab 3 -state disabled; st
nb; .n select 1; .n tab 1 -state hidden; st
nb; .n select 1; .n tab 2 -state disabled; .n forget 1; st
nb; .n select 1; .n tab 2 -state disabled; .n hide 1; st
nb; foreach i {1 2 3} {.n tab $i -state disabled}; .n tab 0 -state disabled; st
nb; .n select 3; .n tab 2 -state disabled; .n forget 3; st
nb; .n select 1; .n tab 1 -state disabled; .n tab 1 -state normal; st
foreach s {disabled hidden} {destroy .n; ttk::notebook .n; pack .n; .n add [frame .n.a] -text a -state $s; puts "add $s"; st; .n add [frame .n.b] -text b; st; update; st}
destroy .n; ttk::notebook .n; .n insert 0 [frame .n.a] -state disabled; st; .n tab 0 -state normal; st
update
puts END
exit
