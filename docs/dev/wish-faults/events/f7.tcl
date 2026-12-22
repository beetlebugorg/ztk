toplevel .t; wm geometry .t 200x100+20+30; frame .t.a -width 60 -height 60; place .t.a -x 10 -y 5; update
bind .t.a <Button-1> {puts "f7 %x,%y %X,%Y"}
event generate .t.a <Button-1> -x 3 -y 4
exit
