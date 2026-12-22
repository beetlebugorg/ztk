package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {entry spinbox ttk::entry ttk::combobox} {$c .e -state disabled
foreach s {{.e delete sel.first} {.e delete sel.first sel.last} {.e index sel.first} {.e insert sel.first x} {.e icursor sel.first} {.e delete bogus} {.e insert bogus x}} {T $s}
.e configure -state normal; T {.e delete sel.first sel.last}; destroy .e}
update
puts END
exit
