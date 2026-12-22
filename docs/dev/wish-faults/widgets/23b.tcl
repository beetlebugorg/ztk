package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
frame .f; frame .f.x; ttk::notebook .n; pack .n; .n add [frame .n.a]; .n add [frame .n.b]
T {pack .n.a -in .n}; T {winfo manager .n.a}; T {.n tabs}
frame .g; frame .g.x; grid .g.x; T {pack .g.x}; T {winfo manager .g.x}
frame .h; frame .h.x; frame .h.y; pack .h.x .h.y; T {grid .h.x}; T {winfo manager .h.x}
ttk::notebook .z; .z add [frame .z.a]; T {pack .z.a}; T {.z add .z.a}; T {.z tabs}
update
puts END
exit
