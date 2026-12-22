package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::combobox .c -values {b b a}; pack .c; update; focus -force .c; update
.c current 1; T {event generate .c <Down>}; update
if {[winfo exists .c.popdown.f.l]} {T {.c.popdown.f.l curselection}}
T {ttk::combobox::Unpost .c}; T {.c current}
set v b; .c configure -textvariable v; T {.c current}; .c current 1; T {.c current}; set v a; T {.c current}; set v b; T {.c current}
.c current 1; .c configure -values {x b b}; T {.c current}
.c current 1; .c configure -values {b}; T {.c current}
update
puts END
exit
