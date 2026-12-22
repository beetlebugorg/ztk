package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
listbox .l -selectmode browse; pack .l; .l insert end a b c d e; bind .l <<ListboxSelect>> {puts "  EV [.l curselection]"}
update; focus -force .l; update
foreach m {browse single multiple} {.l configure -selectmode $m; .l selection clear 0 end; .l activate 2; puts $m
foreach k {Control-Shift-space Shift-Select} {event generate .l <$k>; update; puts "$k [.l curselection]"}}
update
puts END
exit
