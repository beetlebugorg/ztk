package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {ttk::entry entry} {
$c .e; .e insert 0 hello; .e configure -validate key -validatecommand {.e delete 0 end; expr 1}
T {.e insert end WORLD}; T {.e get}; T {.e index insert}
.e delete 0 end; .e insert 0 hello; .e configure -validate key; T {.e delete 3 5}; T {.e get}; T {.e index insert}
destroy .e}
update
puts END
exit
