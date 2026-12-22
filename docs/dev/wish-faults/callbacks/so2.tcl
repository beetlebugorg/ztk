ttk::treeview .t -columns c; pack .t
.t insert {} end -id holder
.t insert holder end -id other -values other
.t insert {} end -id e1 -text emptyitem -values {{}}
foreach i {x3 x1 x2} {.t insert {} end -id $i -values $i}
.t item holder -values h
proc cmp {a b} { if {[.t exists e1]} {.t delete e1; .t move other {} end; set ::z [string repeat Q 300]}; string compare $a $b }
puts [catch {.t sort {} -column c -ignoreempty -command cmp} r]:$r
puts [.t children {}]
update
puts end
