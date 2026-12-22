text .t; pack .t; set n 0
bind .t <<WidgetViewSync>> {if {%d} {incr n; if {$n>5000} {puts "loop: $n"; exit}; .t insert end \n}}
update
.t insert end x
after 300 {puts "timer ran, n=$n"; exit}
update; puts "update returned, n=$n"
vwait forever
