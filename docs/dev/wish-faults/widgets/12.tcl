package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
puts "ws [tk windowingsystem]"
foreach c {entry spinbox ttk::entry ttk::spinbox ttk::combobox} {
 $c .e; pack .e; update; focus -force .e; update
 foreach k {b f h d k t a e i Left Right BackSpace Delete Home End} {
  .e delete 0 end; .e insert 0 abcdef; .e icursor 3; .e selection clear
  if {$k in {Left Right BackSpace Delete Home End}} {set s $k} else {set s Control-$k}
  event generate .e <$s>; update; puts "$c $s [.e get] [.e index insert]"
 }
 foreach k {b f d BackSpace Delete Left Right} {
  .e delete 0 end; .e insert 0 "ab cd ef gh"; .e icursor 5; .e selection clear
  set m [expr {[string length $k]>1 && $k in {Left Right} ? "Control" : "Meta"}]
  event generate .e <$m-$k>; update; puts "$c $m-$k [.e get] [.e index insert]"
 }
 foreach k {k d h} {
  .e delete 0 end; .e insert 0 "abcdef"; .e icursor 3; .e selection range 1 5
  event generate .e <Control-$k>; update; puts "$c sel Control-$k [.e get] [.e index insert] [.e selection present]"
 }
 destroy .e
}
update
puts END
exit
