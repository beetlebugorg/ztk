package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {ttk::entry ttk::spinbox ttk::combobox entry} {
puts "- $c"
$c .e -validate key -validatecommand {set x abc}
T {.e insert 0 a}; T {.e get}; T {.e cget -validate}; update
T {.e configure -validate key}; T {.e delete 0 end}; T {.e get}; T {.e cget -validate}; update
.e configure -validate all
T {.e validate}; update
.e configure -validate all -validatecommand {error boom}
T {.e insert 0 a}; T {.e get};T {.e cget -validate}; update; T {.e validate}; update
destroy .e
}
update
puts END
exit
