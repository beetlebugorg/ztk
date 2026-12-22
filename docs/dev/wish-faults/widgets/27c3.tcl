package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {entry spinbox} {$c .e; .e insert 0 abc; .e configure -state disabled
foreach s {{.e selection from bogus} {.e selection to bogus} {.e selection adjust bogus} {.e selection range bogus end} {.e selection range 0 bogus} {.e selection to sel.first} {.e selection range 0 2} {.e selection present}} {T $s}
destroy .e}
update
puts END
exit
