wm geometry . 300x200
proc S {t args} {update; puts $t; foreach w $args {puts "  $w [winfo geometry $w] mapped=[winfo ismapped $w]"}}
frame .a -bg red                          ;# the content, made before its container
label .a.x -text hi
frame .b
pack .a.x
pack .a -in .b -fill x
pack .b -fill x
S pack .b .a .a.x
update; update idletasks
S again .a.x
pack configure .b -padx 5; S "after a change" .a .a.x
wm geometry . 320x200; S "resize" .a .a.x
destroy .a .b
frame .a; frame .a.x -width 10 -height 10; frame .b
grid .a.x; grid .a -in .b; grid .b
S grid .b .a .a.x
destroy .a .b
frame .a -width 50 -height 50; frame .a.x -width 10 -height 10; frame .b
place .a.x -x 4; pack .a -in .b ; pack .b
S place .b .a .a.x
exit
