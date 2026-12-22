proc r {l s} {puts "$l [catch {uplevel #0 $s} e]:$e"}
trace add variable v write {error x;#}
proc bgerror m {puts bg=$m}
foreach c {scale ttk::scale} {
 catch {destroy .s}; catch {unset v}; 
 trace add variable v write {error x;#}
 $c .s -from 0 -to 10
 r "$c new-var" {.s configure -variable v}
 r "$c exists" {info exists v}
 r "$c set" {.s set 3}
 r "$c get" {.s get}
 r "$c val" {set v}
 r "$c value+var" {.s configure -variable v -from 1}
 r "$c to" {.s configure -to 2}
 r "$c get" {.s get}
 update
 catch {destroy .t}
 catch {unset w}; trace add variable w write {error y;#}
 r "$c create" "$c .t -from 0 -to 10 -variable w"
 r "$c ex" {winfo exists .t}
 trace remove variable v write {error x;#}; trace remove variable w write {error y;#}
}
foreach c {ttk::progressbar} {catch {destroy .s}; catch {unset v}; trace add variable v write {error x;#}; $c .s; r "$c var" {.s configure -variable v}; r "$c step" {.s step 2}; r "$c value" {.s cget -value} }
