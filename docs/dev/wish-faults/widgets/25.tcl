package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach c {ttk::combobox ttk::spinbox} {
 $c .c -values {a b c d}; pack .c; .c set b; update
 bind .c <<ComboboxSelected>> {puts "  SEL [%W get]"}
 foreach e {{<MouseWheel> -delta -120} {<MouseWheel> -delta 120} <Button-5> <Button-4> {<MouseWheel> -delta -1200}} {T "event generate .c $e -x 5 -y 5"; update; puts " [.c get]"}
 destroy .c
}
ttk::spinbox .c -from 0 -to 10; pack .c; .c set 5; update; foreach e {{<MouseWheel> -delta -120} <Button-4>} {T "event generate .c $e -x 5 -y 5"; update; puts " [.c get]"}
spinbox .s -from 0 -to 10; pack .s; .s delete 0 end; .s insert 0 5; update; foreach e {{<MouseWheel> -delta -120} <Button-4>} {T "event generate .s $e -x 5 -y 5"; update; puts " [.s get]"}
ttk::notebook .n; pack .n; foreach i {a b c} {.n add [frame .n.$i -width 90 -height 50] -text $i}; update
foreach e {{<MouseWheel> -delta -120} {<MouseWheel> -delta -120} {<MouseWheel> -delta 120} <Button-5>} {T "event generate .n $e -x 8 -y 8"; update; puts " [.n select]"}
T {event generate .n <MouseWheel> -delta -120 -x 40 -y 60}; update; puts " [.n select]"
T {llength [bind TCombobox <MouseWheel>]>0}
update
puts END
exit
