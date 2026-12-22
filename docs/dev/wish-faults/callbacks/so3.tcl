ttk::treeview .t -columns c; pack .t
foreach p {p1 p2 p3} { .t insert {} end -id $p -values $p
foreach i {x3 x1 x2} {.t insert $p end -id $p$i -values $i}}
proc cmp {a b} { if {[string match x* $a] && [.t exists p2]} {.t delete {p2 p3}; set ::z [string repeat Q 200]}; string compare $a $b }
puts [catch {.t sort {} -column c -recurse -command cmp} r]:$r
puts [.t children {}]
