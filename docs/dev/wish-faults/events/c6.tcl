wm geometry . 200x100+0+0; update
proc S t {update; puts "$t [winfo geometry .t] [wm geometry .t] [winfo rootx .t]"}
toplevel .t; wm geometry .t 60x60+600+10; S plain; destroy .t
toplevel .t; wm geometry .t 60x60+600+10; S again; destroy .t
toplevel .t; wm geometry .t 60x60+600+10; S x; destroy .t; update
wm withdraw .; update; toplevel .t; wm geometry .t 60x60+600+10; S "withdrawn ."; destroy .t; wm deiconify .; update
toplevel .t; wm geometry .t 60x60+600+10; S "after"; wm geometry .t +50+60; S move; wm geometry .t 70x70; S size; wm withdraw .t; wm geometry .t +90+90; S "wd move"; wm deiconify .t; S de; destroy .t
wm withdraw .; toplevel .t; wm geometry .t +600+10; S "only pos"; wm geometry .t +300+10; S "move";
frame .t.f -width 5 -height 5; pack .t.f; S content; destroy .t; wm deiconify .; update
wm geometry . 200x100+30+40; update; puts [winfo rootx .],[winfo geometry .]; wm withdraw .; wm geometry . +50+60; wm deiconify .; update;  puts [winfo rootx .],[winfo geometry .]
exit
