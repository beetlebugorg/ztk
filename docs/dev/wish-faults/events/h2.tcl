proc bgerror m {}
set ::dep 0
proc A s {if {$::dep>6||[incr ::cnt]>400} return; incr ::dep; catch {uplevel #0 $s}; incr ::dep -1}
puts S41; flush stdout; set ::cnt 0; set ::dep 0; foreach a [after info] {after cancel $a}; eval destroy [winfo children .]; foreach b [bind T] {bind T $b {}}
A {ttk::notebook .a}
A {ttk::spinbox .b}
A {button .a.c}
A {ttk::entry .b.d}
A {frame .a.c.e}
A {toplevel .t}
A {ttk::combobox .t.f}
A {wm geometry .t 69x270}
A {wm geometry .t 247x210}
A {place .a.c -x 3 -y 4 -relwidth .5}
A {bind all <Enter> {+A {place forget .b}; }}
A {bind .a <<V>> {A {lower .b.d}; }}
A {bind .t.f <Expose> {A {pack .b -in .t.f}; break}}
after 50 {set ::v 1}
A {place .a.c.e -x 3 -y 4 -relwidth .5 -in .t}
A {event generate .t.f <<V>> -when head}
A {update idletasks}
A {event generate .b.d <Configure>}
A {grab .a.c}
A {focus -force .t}
A {pack forget .t}
A {event generate .b <<NoManagedChild>> -when head}
A {event generate .t <Button-1> -x 32 -y 39}
A {event generate .b <Configure>}
A {grab .t.f}
A {after 1 {after 0 {place .t.f -x 3 -y 4 -relwidth .5}}}
A {toplevel .b.d}
A {destroy .a.c}
A update
puts DONE;exit
