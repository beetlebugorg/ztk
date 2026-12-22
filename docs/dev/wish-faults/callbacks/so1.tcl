ttk::treeview .t -columns c; pack .t
.t insert {} end -id P -text P
foreach i {x3 x1 x2} {.t insert P end -id $i -values $i}
proc cmp {a b} { if {[.t exists P]} {.t delete P; set ::z [string repeat Q 200]}; string compare $a $b }
puts [catch {.t sort P -column c -command cmp} r]:$r
puts [.t children {}]
