spinbox .s -from 5.25 -to 10; pack .s
puts [catch {.s configure -from 5.25 -to 3} r]:$r
set z [string repeat Q 4]
puts [.s cget -from]/[.s cget -to]
puts [.s configure -from]
