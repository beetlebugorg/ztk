package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::entry .e -validate key -validatecommand {.e delete 0 end; .e insert 0 [string toupper %P]; expr 0}; pack .e; update; focus -force .e; update
foreach k {a b c} {event generate .e <Key-$k>; update; puts [.e get]}
ttk::entry .f -textvariable v -validate key -validatecommand {set ::v [string toupper %P]; expr 1}
.f insert end a; T {.f get}; .f insert end b; T {.f get}; .f delete 0 1; T {.f get}
update
puts END
exit
