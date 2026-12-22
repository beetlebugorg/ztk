frame .f -width 40 -height 40; frame .f.a -width 90 -height 70
pack .f.a; pack .f; update; puts "f3 before [winfo geometry .f]"
pack propagate .f 0; update; puts "f3 after [winfo geometry .f]"
exit
