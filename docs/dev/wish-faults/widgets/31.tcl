package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::combobox .c -values {a b c} -textvariable v; pack .c
trace add variable v write {error boom; list}
T {.c current 1}; T {.c get}; T {set v}; T {.c current}; update
T {.c set c}; T {.c get}; T {set v}; update
T {.c insert end q}; T {.c get}; update
ttk::entry .e -textvariable w; trace add variable w write {error bam;list}
T {.e insert 0 a}; T {.e get}; update
ttk::spinbox .s -textvariable s -from 0 -to 9; trace add variable s write {error sam;list}; T {.s set 4}; T {.s get}; update
entry .k -textvariable k; trace add variable k write {error kam;list}; T {.k insert 0 a}; T {.k get}; update
update
puts END
exit
