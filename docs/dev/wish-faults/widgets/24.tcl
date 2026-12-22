package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach vals {{b b a} {{} {} x}} {
ttk::combobox .c -values $vals; pack .c
T {.c current}; T {.c current 1}; T {.c current}; T {.c get}
T {.c current 0}; T {.c current}
.c current 1; .c set b; T {.c current}
.c set zz; T {.c current}; .c set b; T {.c current}
.c current 1; .c configure -values {q r b b}; T {.c current}
.c current 2; .c delete 0 end; .c insert 0 b; T {.c current}
destroy .c}
ttk::combobox .c -values {b b a}; pack .c; update; focus -force .c; update; .c current 1
foreach k {Down Down} {event generate .c <$k>; update; puts "open? [.c current]"; break}
update
puts END
exit
