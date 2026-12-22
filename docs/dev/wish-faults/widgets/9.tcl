package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach k {Down Up End Home Next Prior space Return Right Left Shift-Down} {
 ttk::treeview .t; pack .t
 foreach i {a b c d e f} {.t insert {} end -id $i -text $i}
 update; focus -force .t; update
 event generate .t <$k>; update; puts "$k sel=[.t selection] focus=[.t focus]"
 destroy .t
}
update
puts END
exit
