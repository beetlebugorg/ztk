package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
menu .m -tearoff 0; .m add command -label x -underline 0 -state normal
T {.m entryconfigure 0 -label y -underline zz}; T {.m entrycget 0 -label}
T {.m entryconfigure 0 -label y -state bad}; T {.m entrycget 0 -label}
T {.m entryconfigure 0 -label y -nosuch 1}; T {.m entrycget 0 -label}
T {.m entryconfigure 0 -label y -foreground nocolor}; T {.m entrycget 0 -label}
T {.m entryconfigure 0 -label y -foreground}; T {.m entrycget 0 -label}
T {.m configure -borderwidth 7 -relief bad}; T {.m cget -borderwidth}
T {.m add command -label z -underline zz}; T {.m index end}
button .b -text x; T {.b configure -text y -underline zz}; T {.b cget -text}
ttk::notebook .n; .n add [frame .n.a] -text x; T {.n tab 0 -text y -underline zz}; T {.n tab 0 -text}
T {.n tab 0 -text y -state bad}; T {.n tab 0 -text}
ttk::treeview .t; .t insert {} end -id a -text x; T {.t item a -text y -open bad}; T {.t item a -text}
ttk::combobox .c; T {.c configure -width 9 -height zz}; T {.c cget -width}
update
puts END
exit
