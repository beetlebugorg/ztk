rename wm _wm
proc wm {args} { if {[lindex $args 0] eq "protocol" && !$::in} { set ::in 1; ztk::document create doctwo; error stop }; uplevel 1 _wm $args }
set in 0
text .t -undo 1; pack .t; text .t2 -undo 1; pack .t2
puts [catch {ztk::document create docone -history .t -window .} r]:$r
for {set i 0} {$i<40} {incr i} {set v$i [string repeat Q [expr {$i*12}]]; label .l$i -text [string repeat Z 60]}
.t insert end hello; .t2 insert end hello
update
puts [catch {ztk::document create docthree -history .t2} r]:$r
.t insert end hello; .t2 insert end hello
puts [catch {doctwo configure -history .t} r]:$r
.t insert end hello; update; puts end
