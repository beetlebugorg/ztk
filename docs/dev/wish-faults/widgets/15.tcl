package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {ttk::entry ttk::spinbox ttk::combobox entry} {
puts "- $c"
$c .e
if {$c ne "ttk::combobox" || 1} {catch {.e configure -validate all -validatecommand {.e insert end Q; expr 1}}}
T {.e insert 0 abc}; T {.e get}; T {.e cget -validate}
T {.e insert end d}; T {.e get}
destroy .e
}
ttk::entry .f; .f insert 0 hello; .f configure -validate all -validatecommand {.f delete 0 end; expr 1}
T {.f delete 0 1}; T {.f get}; T {.f cget -validate}
set v 1; ttk::entry .g -textvariable v -validate all -validatecommand {set ::v changed; expr 1}
T {.g insert end 2}; T {.g get}; T {set v}
update
puts END
exit
