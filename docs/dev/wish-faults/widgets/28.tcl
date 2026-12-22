package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {entry spinbox ttk::entry ttk::spinbox ttk::combobox} {
puts "- $c"
$c .e -validate key -validatecommand {error boom}
puts before; catch {.e insert 0 a} r; puts "after $r"; update idletasks; puts idle; update; puts upd
$c .f -validate key -validatecommand {expr 0} -invalidcommand {error inv}
puts before; catch {.f insert 0 a} r; puts "after $r"; update idletasks; puts idle; update; puts upd
$c .g -validate key -validatecommand {set z notbool}
puts before; catch {.g insert 0 a} r; puts "after $r"; update idletasks; puts idle; update; puts upd
destroy .e .f .g
}
update
puts END
exit
