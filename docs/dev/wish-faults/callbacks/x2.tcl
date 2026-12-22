text .a -undo 1; pack .a; .a peer create .b; pack .b
.a insert end "one\ntwo\nthree\n"; .a edit separator
rename .a _a
proc .a {args} { if {[lindex $args 0] in {insert delete}} { destroy .a; return }; _a {*}$args }
puts [catch {.a edit undo} r]:$r
puts exists=[winfo exists .a],[winfo exists .b]
proc deep n { if {$n} {deep [expr {$n-1}]; .b insert 1.0 "x\ny\n"; .b delete 1.0 2.0 ; if {$n%5==0} {.b edit undo} } }
.b configure -undo 1
deep 40
bind .b <<Foo>> {.b insert 1.0 "q\nr\n"; .b delete 1.0 3.0}
event generate .b <<Foo>>
update
puts [.b count -lines 1.0 end]
puts alive
