package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::treeview .t -columns {x y} -show {headings}; pack .t
T {.t configure -displaycolumns {q}}; T {.t cget -displaycolumns}
T {.t configure -show {bad}}; T {.t cget -show}
T {.t configure -columns {x y q} -displaycolumns {q bad}}; T {.t cget -columns}
update
puts END
exit
