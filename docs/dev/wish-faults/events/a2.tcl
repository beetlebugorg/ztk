source pre.tcl
foreach {w h pad} {0 10 5  0 10 0  1 10 0  2 10 0 10 1 0  10 0 0 1 1 0} {
 R
 if {$pad} {grid rowconfigure . 0 -pad $pad}
 frame .c -width $w -height $h; grid .c; update
 puts "$w $h $pad: [winfo geometry .c] [winfo ismapped .c]"
 frame .d -width 20 -height 20; grid .d; update
 puts "  [winfo geometry .c] [winfo ismapped .c]"
}
R
frame .c -width 1 -height 10; pack .c; update;  puts "[winfo geometry .c] [winfo ismapped .c]"
exit
