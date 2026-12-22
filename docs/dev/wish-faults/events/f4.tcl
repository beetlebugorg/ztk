frame .a -width 10 -height 10; toplevel .t
puts "f4 [catch {pack .a -in .t} m] $m"; update; puts "f4 [winfo ismapped .a] [winfo rootx .a]"
puts "f4 [catch {place .a -in .t} m] $m"
exit
