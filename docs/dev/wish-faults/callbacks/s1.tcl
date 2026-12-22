ttk::scale .s -from 0 -to 10 -value 5.25
set v 7.125
trace add variable v write {error x;#}
puts [catch {.s configure -variable v -value 5.25} r]:$r
puts [.s cget -value]
puts [.s configure -value]
