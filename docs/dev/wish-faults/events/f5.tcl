foreach w {a b c} {frame .$w -width 10 -height 10}
grid .a -column 2
grid .a .b .c
puts "f5 [dict get [grid info .b] -column] [dict get [grid info .c] -column] [grid size .]"
grid forget .a .b .c
grid .c - x
puts "f5b [catch {grid .c .c .b ^ -column 0} m] $m"
exit
