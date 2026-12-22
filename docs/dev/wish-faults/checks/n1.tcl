ttk::notebook .a; ttk::notebook .b; pack .a .b; frame .f; .a add .f; .b add .f; update; destroy .f; update
foreach i {0 1 2 3} {frame .g$i}
puts "tabs=[.a tabs]"; flush stdout
