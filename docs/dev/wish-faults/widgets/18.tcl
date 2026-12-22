package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
foreach ix {99 end 2 3 1 last {}} {
 menu .m -tearoff 0; .m add command -label a; .m add command -label b
 T ".m insert [list $ix] command -label X"
 set o {}; for {set i 0} {$i<=[.m index end]} {incr i} {lappend o [.m entrycget $i -label]}; puts "$ix: $o"; destroy .m
}
foreach ix {99 0 1 end} {
 menu .m -tearoff 1; .m add command -label a
 T ".m insert $ix command -label X"
 set o {}; for {set i 0} {$i<=[.m index end]} {incr i} {lappend o [.m type $i]:[expr {[.m type $i] eq "tearoff"?"":[.m entrycget $i -label]}]}; puts "tear $ix: $o"; destroy .m
}
menu .m -tearoff 0; T {.m insert 99 command -label first}; T {.m entrycget 99 -label}; T {.m index 99}
update
puts END
exit
