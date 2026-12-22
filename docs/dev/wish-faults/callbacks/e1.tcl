ttk::entry .e -validate none; pack .e
.e insert 0 "abcdefghijklmnop"
.e configure -validate key -validatecommand {vc}
proc vc {} {.e delete 0 end; return 1}
puts [catch {.e delete 5 8} r]:$r
puts [.e get]
.e configure -validate none; .e delete 0 end;.e insert 0 "abcdefghijklmnop"; .e configure -validate key
puts [catch {.e insert 10 XYZ} r]:$r
puts [.e get]
