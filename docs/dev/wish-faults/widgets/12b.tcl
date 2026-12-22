package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {entry ttk::entry ttk::spinbox ttk::combobox text} {puts "$c [llength [bind [dict get {entry Entry ttk::entry TEntry ttk::spinbox TSpinbox ttk::combobox TCombobox text Text} $c]]]"}
text .e; pack .e; update; focus -force .e; update
foreach k {b f h d k t a e o n p} {.e delete 1.0 end; .e insert 1.0 "abcdef\nxyz"; .e mark set insert 1.3; event generate .e <Control-$k>; update; puts "text Control-$k [list [.e get 1.0 end-1c]] [.e index insert]"}
foreach k {b f d BackSpace} {.e delete 1.0 end; .e insert 1.0 "ab cd ef"; .e mark set insert 1.5; event generate .e <Meta-$k>; update; puts "text Meta-$k [list [.e get 1.0 end-1c]] [.e index insert]"}
event generate .e <Control-b> ; puts [lsort [bind Entry]]; puts [lsort [bind TEntry]]
update
puts END
exit
