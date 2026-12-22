package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
button .b; entry .e; .e insert 0 hello; ttk::entry .t; .t insert 0 abc; pack .b .e .t; update; focus -force .b; update
T {tk::TabToWindow .e}; update; T {.e selection present}
.e selection clear; focus -force .b; update; event generate .b <Tab>; update; T {.e selection range 1 2}; focus .t; update; T {.t selection present}
focus .e; update; T {.e index sel.first}
event add <<TraverseIn>> <Key-F9>; bind .t <<TraverseIn>> {puts in; break}
focus .e; update; event generate .e <Tab>; update; T {.t selection present}
update
puts END
exit
