text .t; pack .t; frame .t.f -width 20 -height 20; frame .t.g -width 20 -height 20
.t window create 1.0 -window .t.f -create {set ::c 1}
update
bind .t.f <Unmap> {.t delete 1.0 end; foreach i {1 2 3 4 5 6 7 8} {label .l$i -text [string repeat Z 40]; set v$i [string repeat Q [expr {$i*8}]]}}
puts [catch {.t window configure 1.0 -window .t.g -create {set ::c 2}} r]:$r
update
puts [.t dump 1.0 end]
puts alive
