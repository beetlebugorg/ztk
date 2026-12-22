text .t; pack .t
.t insert end "aaaa bbbb cccc dddd\n"
.t tag add firsttagname 1.2 1.8
.t tag add secondtagname 1.4 1.9
proc cb {k v i} { puts "$k <$v> $i"; catch {.t tag delete firsttagname secondtagname}; incr ::k; for {set j 0} {$j<5} {incr j} {label .l$::k$j -text [string repeat Z 12] -textvariable [string repeat Y 13]} }
puts [catch {.t dump -tag -command cb 1.0 end} r]:$r
