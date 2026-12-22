text .a -undo 1; pack .a
.a insert end "one\ntwo\nthree\n"; .a edit separator
rename .a _a
proc .a {args} { if {[lindex $args 0] in {insert delete} && ![winfo exists .b]} { _a peer create .b; pack .b }; uplevel 1 _a $args }
puts [catch {.a edit undo} r]:$r
.b insert 1.0 "x\ny\n"
puts [.b get 1.0 end]
.a insert 1.0 "x\ny\n"
.b configure -startline 2 -endline 3
puts <[.b get 1.0 end]>
.a delete 1.0 end
destroy .b
.a insert 1.0 "x\ny\n"
.a delete 1.0 3.0
update
puts <[.a get 1.0 end]>
puts alive
