wm geometry . 300x200+0+0; update
proc ev {} {foreach w {.f .f.p .f.p.k} {foreach e {Map Unmap Visibility Destroy} {bind $w <$e> "lappend ::log $e:%W"}}}
foreach {mg opt} {pack {} grid {} place {-x 0 -y 0}} {
 puts "== $mg"
 frame .f -width 50 -height 50; frame .f.p -width 30 -height 30; frame .f.p.k -width 10 -height 10; ev
 set log {}
 $mg .f.p {*}$opt; $mg .f.p.k {*}$opt; pack .f; update; puts "map: $log"; set log {}
 pack forget .f; puts "forget now: $log | [winfo ismapped .f] [winfo ismapped .f.p] [winfo ismapped .f.p.k]"; update; puts "forget: $log | [winfo ismapped .f] [winfo ismapped .f.p] [winfo ismapped .f.p.k]"; set log {}
 pack .f; update; puts "again: $log"; set log {}
 $mg forget .f.p; update; puts "inner forget: $log"; set log {}
 $mg .f.p {*}$opt; update; puts "inner back: $log"; set log {}
 destroy .f; update; puts "destroy: $log"
}
toplevel .t; frame .t.p -width 9 -height 9; pack .t.p; set log {}; foreach w {.t .t.p} {foreach e {Map Unmap} {bind $w <$e> "lappend ::log $e:%W"}}
update; puts $log; set log {}; wm withdraw .t; puts "wd now $log"; update; puts "wd $log [winfo ismapped .t.p]"; set log {}; wm deiconify .t; puts "de now $log [winfo ismapped .t]"; update; puts "de $log"
destroy .t
toplevel .a; toplevel .b; update; puts [wm stackorder .]; raise .a; update; puts [wm stackorder .]; lower .b; update; puts [wm stackorder .]; raise . .a;update; puts [wm stackorder .]
destroy .a .b
frame .f -width 50 -height 50; frame .f.g -width 20 -height 20; place .f -x 10 -y 10; place .f.g -x 40 -y 0; frame .h -width 30 -height 30; place .h -x 0 -y 0; update
foreach {x y} {0 0 9 9 10 10 29 29 30 30 50 10 59 10 60 10 299 199 300 100 -1 0} {puts -nonewline "$x,$y=[winfo containing $x $y] "}; puts ""
lower .h; update; puts [winfo containing 15 15]; place forget .f; puts [winfo containing 55 15]; update;  puts [winfo containing 55 15]
exit
