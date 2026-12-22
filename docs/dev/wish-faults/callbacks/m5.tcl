label .l -text aaaaaaaaaaaaaaaa; pack .l
trace add variable v write {.l configure -text bbbbbbbbbbb; error x ;#}
puts [catch {.l configure -text aaaaaaaaaaaaaaaa -textvariable v} r]:$r
puts text=[.l cget -text]
.l configure -text newnew
puts text=[.l cget -text]
