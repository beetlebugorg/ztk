frame .f -width 100 -height 50
frame .f.a -width 10 -height 10
pack .f.a
pack forget .f.a
pack .f
update
puts "f2 frame [winfo geometry .f]"
toplevel .t -width 100 -height 50; frame .t.a; pack .t.a; pack forget .t.a; update; puts "f2 top [winfo width .t]x[winfo height .t]"
ttk::frame .g -width 100 -height 50; grid [frame .g.a]; grid forget .g.a; pack .g; update; puts "f2 ttk [winfo width .g]x[winfo height .g]"
exit
