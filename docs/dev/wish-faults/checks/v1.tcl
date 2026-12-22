frame .a; label .a.x -text hi; frame .b; pack .a.x; pack .a -in .b -fill x; pack .b -fill x; update
puts "b1 mapped=[winfo ismapped .a.x]"
flush stdout
