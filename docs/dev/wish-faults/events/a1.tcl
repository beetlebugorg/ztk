proc p x {puts [show $x]}
source pre.tcl
R
frame .a -width 50 -height 50; frame .a.k -width 10 -height 10; frame .a.l -width 10 -height 10
place .a.k -x 1; frame .a.l.m -width 5 -height 5; pack .a.l.m; update
puts "[winfo ismapped .a.k] [winfo ismapped .a.l] [winfo ismapped .a.l.m]"
place .a -x 0; update
puts "[winfo ismapped .a.k]"
place forget .a; update
puts "[winfo ismapped .a.k]"
toplevel .t -width 20 -height 0;update; puts "[winfo geometry .t] [winfo reqwidth .t]"
toplevel .t2 -width 0 -height 0;update; puts "[winfo geometry .t2] [winfo reqwidth .t2]"
toplevel .t3 -width 0 -height 30;update; puts "[winfo geometry .t3] [winfo reqwidth .t3]"
toplevel .t4 ;update; puts "[winfo geometry .t4] [winfo reqwidth .t4]"
frame .t4.f -width 30 -height 20; pack .t4.f; update; puts "[winfo geometry .t4] [winfo reqwidth .t4]"
destroy .t4.f; update; puts "[winfo geometry .t4] [winfo reqwidth .t4]"
frame .q -width 100 -height 1
foreach w {25 50 75 99} rw {.333 .25 .1 .5} { frame .q.$w; place .q.$w -anchor center -relx .5 -y 4 -height 1 -relheight 1 -width $w -relwidth $rw}
pack .q; update; foreach w {25 50 75 99} {puts [winfo geometry .q.$w]}
exit
