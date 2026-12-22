source pre.tcl
proc S {t args} {update; puts $t; foreach w $args {puts "  $w [winfo geometry $w] r[winfo reqwidth $w]x[winfo reqheight $w] [grid info $w]"}}
R
foreach w {a b c} {frame .$w -width 10 -height 10}
grid .a -column 2; grid .a .b; S 1 .a .b
grid forget .a .b; grid .a -column 2 -columnspan 3; grid .a .b; S 2 .a .b
grid forget .a .b; grid .a -column 2 -columnspan 3; grid .a - .b; S 3 .a .b
grid forget .a .b; grid .a -column 2 -row 3; grid .b .a; S 4 .a .b
grid forget .a .b; grid .a -column 2 -row 3; grid .b .a .c; S 5 .a .b .c
grid forget .a .b .c; grid .a -row 3 -rowspan 2; grid .b .a; S 6 .a .b
grid forget .a .b .c; grid .a -row 3 -rowspan 2; grid .a .b; S 6 .a .b
R; puts I
foreach k {frame labelframe toplevel ttk::frame ttk::labelframe} {
 $k .f -width 50 -height 40; frame .f.a -width 20 -height 20
 if {$k ne "toplevel"} {pack .f}
 pack .f.a; update; puts "$k [winfo width .f] [winfo reqwidth .f]"
 pack forget .f.a; update; puts "$k forget [winfo width .f] [winfo reqwidth .f]"
 grid .f.a;  update; puts "$k grid [winfo width .f] [winfo reqwidth .f]"
 destroy .f.a; update;puts "$k destroy [winfo width .f] [winfo reqwidth .f]"
 destroy .f
}
exit
