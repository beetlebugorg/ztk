proc bgerror m {puts "bg: $m"}
text .t; pack .t
proc fill {} {set n 5; .t window create end -create {puts "level [info level], n [info exists n]"; set n 7; frame .t.f}; update; puts "local n=$n"}
fill; exit
