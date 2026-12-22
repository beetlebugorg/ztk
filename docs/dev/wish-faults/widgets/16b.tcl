package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {ttk::entry entry} {
$c .e; pack .e; update; focus -force .e; update
foreach s {{error boom} {set x abc}} {.e configure -validate key -validatecommand $s; puts "- $c $s"; event generate .e <Key-a>; puts gen; update; T {.e get}; T {.e cget -validate}}
.e configure -validate key -validatecommand {expr 0} -invalidcommand {error inv}; event generate .e <Key-a>; puts gen; update; T {.e cget -validate}
destroy .e}
update
puts END
exit
