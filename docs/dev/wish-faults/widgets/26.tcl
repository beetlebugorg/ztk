package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach m {single browse extended multiple} {
 listbox .l -selectmode $m; pack .l; .l insert end a b c d e; bind .l <<ListboxSelect>> {puts "  EV [.l curselection]"}
 update; focus -force .l; update
 proc ck {i {mod {}}} {lassign [.l bbox $i] x y w h; event generate .l <${mod}ButtonPress-1> -x [expr {$x+2}] -y [expr {$y+4}]; event generate .l <${mod}ButtonRelease-1> -x [expr {$x+2}] -y [expr {$y+4}]; update; puts "$::m $mod$i [.l curselection] act [.l index active]"}
 ck 1; ck 3 Shift-; ck 0 Control-
 foreach k {Shift-Down Shift-Up Control-Down space Shift-space Control-Shift-space} {event generate .l <$k>; update; puts "$m $k [.l curselection] act [.l index active]"}
 destroy .l
}
update
puts END
exit
