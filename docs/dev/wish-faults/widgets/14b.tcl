package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {entry ttk::entry} {$c .e; pack .e; update; focus -force .e; update
foreach ev {<<Clear>> <Control-h> <Control-d>} {.e delete 0 end; .e insert 0 hello; .e selection range 1 3; .e icursor end; event generate .e $ev; update; puts "$c $ev [.e get] [.e index insert]"}
destroy .e}
ttk::entry .e -validate key -validatecommand {puts "V %d %i %S"; expr 1}; pack .e; update; focus -force .e; update; .e insert 0 hello; .e selection range 1 3; event generate .e <Key-X>; update; T {.e get}
update
puts END
exit
