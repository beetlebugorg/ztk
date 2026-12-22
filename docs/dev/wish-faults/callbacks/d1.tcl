# ztk::document: attach fails after the append; a document made inside
rename wm _wm
proc wm {args} { if {[lindex $args 0] eq "protocol" && !$::in} { set ::in 1; ztk::document create doctwo; error stop }; uplevel 1 _wm $args }
set in 0
puts [catch {ztk::document create docone} r]:$r
puts [catch {doctwo cget -window} r]:$r
puts [catch {ztk::document create docthree} r]:$r
update; puts end
