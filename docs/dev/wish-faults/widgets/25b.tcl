package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::style theme use clam
ttk::combobox .c -values {a b c d}; pack .c; .c set b; update
foreach e {{<MouseWheel> -delta -120} {<MouseWheel> -delta 120} <Button-5> <Button-4> {<MouseWheel> -delta -240}} {T "event generate .c $e -x 5 -y 5"; update; puts " [.c get]"}
.c configure -values {b b a}; .c current 1; T {.c current}; T {event generate .c <MouseWheel> -delta -120}; T {.c current}; T {.c get}
update
puts END
exit
