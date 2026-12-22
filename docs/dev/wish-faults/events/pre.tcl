fconfigure stdout -translation lf
wm geometry . 300x200+0+0
proc show s {string map {\n \\n} $s}
set ::sq 0; set ::ln 0
proc T {cmd} {incr ::ln; set c [catch {uplevel #0 $cmd} r]; puts "$::sq.$::ln $cmd => $c [show $r]"}
proc L {args} {puts "$::sq.$::ln   * [show $args]"}
proc all w {set r {}; foreach c [lsort [winfo children $w]] {lappend r $c; foreach x [all $c] {lappend r $x}}; return $r}
proc D {} {update; foreach w [concat . [all .]] {L G $w [winfo geometry $w] m[winfo ismapped $w] v[winfo viewable $w] [winfo manager $w] r[winfo reqwidth $w]x[winfo reqheight $w]}}
proc R {} {incr ::sq; set ::ln 0; catch {grab release [grab current]}; foreach a [after info] {after cancel $a}
 foreach c [winfo children .] {destroy $c}; foreach b [bind .] {bind . $b {}}; foreach v [event info] {if {[string match <<U* $v]} {event delete $v}}
 pack propagate . 1; wm geometry . 300x200; wm minsize . 1 1; wm deiconify . 
 foreach i {0 1 2 3 4 5 6} {grid rowconfigure . $i -weight 0 -minsize 0 -pad 0 -uniform {}; grid columnconfigure . $i -weight 0 -minsize 0 -pad 0 -uniform {}}; grid anchor . nw
 focus -force .; update; puts "=== $::sq"}
