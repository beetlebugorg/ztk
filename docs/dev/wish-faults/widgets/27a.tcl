package require Tk
proc bgerror m {puts "BG $m"}
proc T s {if {[catch {uplevel #0 $s} r]} {puts "$s -> ERR $r"} else {puts "$s -> $r"}}
wm geometry . 500x400
set v {a b}; listbox .l -listvariable v; trace add variable v write {puts "W $v";list}
T {.l delete 9}; T {.l delete 5 9}; T {.l delete 1 0}; T {.l delete 0 0}; T {.l insert end}; T {.l insert 0 z}
update
puts END
exit
