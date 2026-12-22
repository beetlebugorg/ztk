text .t; pack .t; update; set n 0; bind .t <<WidgetViewSync>> {if {%d} {incr n; if {$n>3000} {puts HANG; flush stdout; exit}; .t insert end \n}}; .t insert end x; update; puts "rounds $n"
flush stdout
