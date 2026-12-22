frame .a -width 50 -height 20; frame .b -width 50 -height 20
pack .a; puts "f10 [catch {grid columnconfigure . 0 -weight 1} m] $m"
exit
