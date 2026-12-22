package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
ttk::notebook .n; pack .n; foreach i {a b c} {.n add [frame .n.$i -width 90 -height 50] -text $i}; update
foreach i {a b c} {bind .n.$i <Map> {puts " Map %W [winfo ismapped .n.a][winfo ismapped .n.b][winfo ismapped .n.c]"}; bind .n.$i <Unmap> {puts " Unmap %W [winfo ismapped .n.a][winfo ismapped .n.b][winfo ismapped .n.c]"}}
bind .n <<NotebookTabChanged>> {puts " TC [.n select] [winfo ismapped .n.a][winfo ismapped .n.b][winfo ismapped .n.c]"}
puts "forget first"; .n forget 0; update
.n insert 0 .n.a -text a; update; puts "select a"; .n select .n.a; update
puts "forget a again"; .n forget .n.a; puts back; update
.n add .n.a; .n select .n.c; update; puts "hide c"; .n hide .n.c; puts back; update
puts "forget last"; .n select .n.a; update; .n forget .n.a; puts back; update
update
puts END
exit
