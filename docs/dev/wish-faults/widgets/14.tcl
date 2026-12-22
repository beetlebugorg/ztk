package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
puts "ws [tk windowingsystem]"
clipboard clear; clipboard append ZZ
foreach c {entry spinbox ttk::entry ttk::spinbox ttk::combobox} {
 $c .e; pack .e; update; focus -force .e; update
 foreach {ins what} {end <Key-X> 1 <Key-X> 0 <Key-X> end <<Paste>> 1 <<Paste>> end <<Cut>> end <BackSpace> end <Delete> 0 <Delete>} {
  .e delete 0 end; .e insert 0 hello; .e selection range 1 3; .e icursor $ins
  event generate .e $what; update; puts "$c ins=$ins $what [.e get] [.e index insert]"
 }
 destroy .e
}
update
puts END
exit
