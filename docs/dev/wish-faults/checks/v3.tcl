toplevel .t; wm geometry .t 100x100+20+30; frame .t.a -width 50 -height 50; place .t.a -x 10 -y 5; update
bind .t.a <Button-1> {puts "f7 %X,%Y"}; event generate .t.a <Button-1> -x 3 -y 4
puts "f10 [catch {frame .q; pack .q; grid columnconfigure . 0 -weight 1} m] $m"
flush stdout
