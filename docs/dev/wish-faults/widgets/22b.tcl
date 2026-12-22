package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::notebook .n; pack .n
T {.n insert 0 [frame .n.a]}; T {.n tabs}
T {.n insert end [frame .n.b]}; T {.n tabs}; T {.n select}
T {.n select .n.b}; T {.n tab .n.b -state disabled}; T {.n select}; T {.n select .n.b}; T {.n select}
bind .n <<NotebookTabChanged>> {puts "TC [.n select]"}
update; T {.n tab .n.a -state disabled}; T {.n select}; update; T {.n tab .n.b -state normal}; update; T {.n select}; T {winfo ismapped .n.a}
update
puts END
exit
