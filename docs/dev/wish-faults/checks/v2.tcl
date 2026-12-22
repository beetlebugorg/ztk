frame .f -width 100 -height 50; frame .f.a; pack .f.a; pack forget .f.a; pack .f; update; puts "f2 [winfo width .f]x[winfo height .f]"
toplevel .t; wm geometry .t 60x60+600+10; update; puts "c7 [winfo geometry .t]"
flush stdout
