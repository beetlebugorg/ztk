proc P s {puts $s}
wm geometry . 200x100+0+0
proc mk {} { eval destroy [winfo children .]; set ::log {}
 frame .f -width 20 -height 20; frame .f.g -width 5 -height 5; pack .f; place .f.g -x 1 -y 1; entry .e; place .e -x 50 -y 0 -width 30 -height 20
 toplevel .t; wm geometry .t 100x80+400+10; frame .t.f -width 20 -height 20; place .t.f -x 1 -y 1; entry .t.e; place .t.e -x 30 -y 30 -width 20 -height 20
 wm deiconify .; update; focus -force .; update
 foreach w {. .f .e .t .t.f .t.e} {bindtags $w Tr}; set ::log {} }
foreach e {FocusIn FocusOut} {bind Tr <$e> "lappend ::log $e:%W:%d"}
proc L t {puts "$t: focus=[focus] log=$::log"; set ::log {}}
mk; grab set -global .t.f; P "g1 [grab current .f] | [grab current .t] | [grab current] | [grab status .t.f]"; grab release .t.f
grab set .t.f; P "g2 [grab current .f] | [grab current .t] | [grab current] | [grab status .t.f]"
grab set .f; P "g3 [grab current .f] | [grab current .t] | [grab current] | [grab status .t.f]"; 
destroy .f; P "g4 [grab current .]"
mk; grab .t.f; wm withdraw .t; update; P "g5 [grab current .]"; grab release .t.f
mk; P "v1 [winfo viewable .t.e] [tk_focusNext .t]"; wm withdraw .t; P "v2 [winfo viewable .t.e] [tk_focusNext .t]"; update;  P "v3 [winfo viewable .t.e] [winfo ismapped .t.e] [tk_focusNext .t]"
mk; focus .t.e; update; L "f1"; wm withdraw .t; update; L "f2 withdraw"; wm deiconify .t; update; L f3; focus .e; update; L f4
mk; wm withdraw .t; update; focus .t.e; update; L "f5 focus in withdrawn"; P [focus -lastfor .t]; wm deiconify .t; update; L "f6"
mk; focus -force .t.e; update; L f7; destroy .t.e; update; L "f8 destroy"; destroy .t; update; L "f9 destroy top"
mk; focus -force .e; update; L f10; destroy .e; update; L f11;P [focus -lastfor .f]
mk; focus .e; focus .f; focus .; update; L f12
mk; focus .t.f; focus .e; update; L f13; P "[focus -lastfor .t] [focus -lastfor .]"; focus .t; update; L f14
mk; focus .e; update; pack forget .e; place forget .e; update; L f15; event generate . <Key-a>; 
mk; focus .f.g; update; L f16; place forget .f.g; update; L f17; focus .e; update; L f18
mk; wm withdraw .; destroy .t; update; toplevel .t; wm geometry .t 60x60+600+10; update; P "w1 [winfo geometry .t]"
mk; wm withdraw .; wm deiconify .; destroy .t; toplevel .t; wm geometry .t 60x60+600+10; update; P "w2 [winfo geometry .t]"
mk; focus -force {}; update; L f20
mk; focus -force .t; wm withdraw .t; focus .e; update; L f21
exit
