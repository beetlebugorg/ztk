# after / tkwait / event -when order, tkwait nesting
proc P s {puts $s}
wm geometry . 200x100+0+0; frame .a -width 50 -height 50; pack .a; focus -force .; update
after idle {lappend l i1; after idle {lappend l i3}; after 0 {lappend l t2}}; after 0 {lappend l t1}; after idle {lappend l i2}
set l {}; update; P "1 $l"; update; P "1b $l"
set l {}; after idle {lappend l i1}; after 0 {lappend l t1}; bind .a <<E>> {lappend ::l %d}; event generate .a <<E>> -data tail1 -when tail; event generate .a <<E>> -data tail2 -when tail; event generate .a <<E>> -data head1 -when head; event generate .a <<E>> -data head2 -when head;  event generate .a <<E>> -data m1 -when mark; event generate .a <<E>> -data m2 -when mark; event generate .a <<E>> -data now; P "2 $l"; update idletasks; P "2i $l"; update; P "2 $l"
set l {}; after idle {lappend l i1}; event generate .a <<E>> -data t -when tail; update idletasks; P "3 $l"; update; P "3 $l"
set l {}; after 5 {set v 1; lappend l A}; after 10 {lappend l B}; tkwait variable v; P "4 $l"; 
set l {}; after 5 {destroy .a; lappend l A}; tkwait window .a; P "5 $l [winfo exists .a]"
after 5 {frame .z -width 5 -height 5; pack .z}; frame .q -width 5 -height 5; after 20 {pack .q}; tkwait visibility .q; P "6 [winfo ismapped .q] [winfo ismapped .z]"
set l {}; after 5 {after 10 {set w 1; lappend l w}; tkwait variable w; lappend l innerdone}; after 7 {set v 1; lappend l v}; tkwait variable v; P "7 $l"
P "8 [catch {tkwait window .nope} m] $m"; P "9 [catch {tkwait visibility .nope} m] $m"
frame .d; after 5 {destroy .d}; P "10 [catch {tkwait visibility .d} m] $m"
set l {}; bind .q <Destroy> {lappend l D1 [winfo exists .q]}; after 5 {destroy .q; lappend l after}; tkwait window .q; P "11 $l"
array set ar {x 1}; after 5 {set ar(x) 2}; tkwait variable ar(x); P "12 $ar(x)"
after 5 {unset ar(x)}; after 15 {set ar(x) 3}; tkwait variable ar(x); P "13 [info exists ar(x)]"
set l {}; set ids [after 5 {lappend l c}]; after cancel {lappend l c}; after idle {lappend l k}; after cancel {lappend l k}; after 10 {set v 1}; tkwait variable v; P "14 $l"
set l {}; foreach t {3 1 2 1} {after $t [list lappend l $t]}; after 30 {set v 1}; tkwait variable v; P "15 $l"
frame .o; bind .o <Destroy> {bind .o <Destroy> {}; catch {frame .o} m; lappend ::l $m [winfo exists .o]}; set l {}; destroy .o; P "16 $l [winfo exists .o]"
catch {destroy .p}; catch {destroy .p}; frame .p; frame .p.q; bind .p <Destroy> {if {"%W" eq ".p"} {lappend ::l %W [winfo children .p] [catch {frame .p.r} m] $m}}; set l {}; destroy .p; P "17 $l [winfo exists .p] [winfo exists .p.r]"
catch {destroy .p}; catch {destroy .p}; frame .p; frame .p.q; frame .p.s; bind .p.q <Destroy> {lappend ::l q; destroy .p}; bind .p.s <Destroy> {lappend ::l s}; bind .p <Destroy> {lappend ::l p}; set l {}; destroy .p.q; P "18 $l [winfo exists .p]"
catch {destroy .p}; catch {destroy .p}; frame .p; bindtags .p {a b c}; bind a <<X>> {lappend l a; bindtags .p {d}}; bind b <<X>> {lappend l b; bind c <<X>> {lappend l C2}}; bind c <<X>> {lappend l c}; bind d <<X>> {lappend l d}; set l {}; event generate .p <<X>>; P "19 $l"
bind a <<X>> {lappend l a; destroy .p}; bindtags .p {a b c}; set l {}; event generate .p <<X>>; P "20 $l"
catch {destroy .p}; catch {destroy .p}; frame .p; bindtags .p {a b}; bind a <<X>> {lappend l a; continue; lappend l no}; bind b <<X>> {lappend l b; return; lappend l no}; set l {}; event generate .p <<X>>; P "21 $l"
bind a <<X>> {lappend l a; return -code break}; set l {}; event generate .p <<X>>; P "22 $l"
bind a <<X>> {lappend l a; break}; bind a <<X>> {+lappend l a2}; set l {}; event generate .p <<X>>; P "23 $l | [bind a <<X>>]"
bind a <<X>> {proc pp {} {return -code continue}; pp; lappend l n}; set l {}; event generate .p <<X>>; P "24 $l"
bind a <<X>> +; P "25 [bind a <<X>>]|[bind a]"; bind a <<X>> {+}; P "[bind a <<X>>]"; 
raise .p; lower .p; frame .p2; raise .p .p2; P "26 [winfo children .]"
tk appname foo; P "27 [tk appname] [winfo name .]"
set l {}; bind .p2 <Configure> {lappend l %w}; pack .p2; .p2 configure -width 20 -height 9; update; .p2 configure -width 30; .p2 configure -width 40; update; P "28 $l"; .p2 configure -width 50; .p2 configure -width 40; update; P "28 $l"
exit
