package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
set v {b a}; listbox .l -listvariable v; pack .l
trace add variable v write {apply {args {if {[llength $::v]>3} {set ::v [lrange $::v end-2 end]}}}}
foreach x {1 2 3 4} {.l insert end $x}; T {set v}; T {.l get 0 end}
listbox .m -listvariable w; set n 0; trace add variable w write {incr n; unset w; list}; T {.m insert end a}; T {info exists w}; T {.m get 0 end}
listbox .o -listvariable u; trace add variable u write {error no;list}; T {.o insert end a}; T {.o get 0 end}; T {set u}
listbox .p -listvariable y; trace add variable y write {set y "a \{b"; list}; T {.p insert end a}; T {.p get 0 end}; T {set y}
entry .e -textvariable z; trace add variable z write {set z [string toupper $z]; list}; .e insert 0 abc; T {.e get}; T {set z}
update
puts END
exit
