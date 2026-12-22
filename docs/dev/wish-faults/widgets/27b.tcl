package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::entry .e; .e insert 0 hello; ttk::combobox .c; ttk::spinbox .s; entry .k
foreach w {.e .c .s .k} {T "$w index anchor"; T "$w index bogus"; T "$w icursor anchor"; T "$w index an"; T "$w selection range anchor end"}
update
puts END
exit
