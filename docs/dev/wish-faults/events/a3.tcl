source pre.tcl
R; puts "A propagate"
foreach mg {pack grid} {
frame .f -width 40 -height 40; frame .f.a -width 90 -height 70; $mg .f.a; $mg .f; update; $mg propagate .f 0; update; puts "$mg [winfo geometry .f] [winfo reqwidth .f]"
destroy .f
frame .f; frame .f.a -width 90 -height 70; $mg .f.a; $mg .f; update; $mg propagate .f 0; update; puts "$mg [winfo geometry .f] [winfo reqwidth .f]"
.f.a configure -width 100; update;  puts "$mg [winfo geometry .f] [winfo reqwidth .f]"
$mg propagate .f 1; update;  puts "$mg [winfo geometry .f] [winfo reqwidth .f]"
$mg forget .f.a; update;puts "forget $mg [winfo geometry .f] [winfo reqwidth .f]"
destroy .f
frame .f; frame .f.a -width 90 -height 70; $mg .f.a; $mg .f;  $mg propagate .f 0; update; puts "noupd $mg [winfo geometry .f] [winfo reqwidth .f]"
destroy .f
frame .f; frame .f.a -width 90 -height 70; $mg .f.a; $mg .f;  update; destroy .f.a; update; puts "destroy $mg [winfo geometry .f] [winfo reqwidth .f]"
destroy .f
frame .f -width 40 -height 30; frame .f.a -width 90 -height 70; $mg .f.a; $mg .f;  update; .f configure -width 45; update; puts "conf $mg [winfo geometry .f] [winfo reqwidth .f]"
.f configure -bg red; update; puts "confbg $mg [winfo geometry .f] [winfo reqwidth .f]"
.f configure -bd 3; update; puts "confbd $mg [winfo geometry .f] [winfo reqwidth .f]"
destroy .f
}
R; puts "B slaves"
foreach w {a b c} {frame .$w -width 10 -height 10; place .$w -x 1}
puts [place slaves .]; place .a -x 5; puts [place slaves .]; place forget .b; place .b -x 1; puts [place slaves .]
puts [winfo children .]
R; puts "C config"
frame .a -width 10 -height 10; pack .a
T {grid columnconfigure . 0 -weight 1}
T {grid rowconfigure . 0 -weight 1}
T {grid columnconfigure . 0}
T {grid size .}
T {pack .a}
destroy .a; frame .a -width 10 -height 10
T {grid .a}
T {grid forget .a}
T {pack .a}
R; puts "D labelframe"
labelframe .l -width 4 -height 4 -bd 2; frame .l.a -width 2 -height 2; pack .l.a; pack .l; update; puts [winfo geometry .l],[winfo geometry .l.a]
labelframe .l2 -width 4 -height 4 -bd 0; frame .l2.a -width 2 -height 2; pack .l2.a; pack .l2; update; puts [winfo geometry .l2],[winfo geometry .l2.a]
R; puts "E colspan"
foreach w {a b c} {frame .$w -width 10 -height 10}
grid .a .b x -columnspan 5; update
foreach w {a b} {puts [grid info .$w]}; puts [grid size .]
grid forget .a .b; grid .a - .b .c -columnspan 2;  foreach w {a b c} {puts [grid info .$w]}; puts [grid size .]
R; puts "F uniform"
frame .b -width 33 -height 10; grid .b -columnspan 2;  grid columnconfigure . 0 -uniform b -pad 5; update; puts [winfo geometry .b]
grid columnconfigure . 0 -uniform {}; update; puts [winfo geometry .b]
grid columnconfigure . 1 -pad 7; update; puts [winfo geometry .b]
R; puts "G ^"
foreach w {a b c} {frame .$w -width 10 -height 10}
T {grid .c - x -sticky nsew}
T {grid .c .c .b ^ -column 0}
T {grid info .c}
T {grid info .b}
R
foreach w {a b c} {frame .$w -width 10 -height 10}
T {grid .c .b}
T {grid .c ^}
T {grid info .c}
T {grid info .b}
R; puts "H toplevel -in"
frame .a -width 10 -height 10; toplevel .t; frame .t.k -width 5 -height 5
T {pack .a -in .t}
T {grid .a -in .t}
T {place .a -in .t}
place forget .a; pack .t.k
T {pack .a -before .t.k}
T {pack .a -after .t.k}
T {pack .t.k -in .}
exit
