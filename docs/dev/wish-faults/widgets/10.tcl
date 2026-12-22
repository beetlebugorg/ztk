package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::treeview .t -columns {x y z} -displaycolumns {z x}; pack .t; update
T {.t configure -columns {x}}
T {.t cget -columns}
T {.t cget -displaycolumns}
T {.t column z}
T {.t configure -columns {x} -displaycolumns {x}}
T {.t cget -columns}
ttk::treeview .u -columns {x y z} -displaycolumns {2 0}
T {.u configure -columns {x}}
T {.u cget -columns}
update
puts END
exit
