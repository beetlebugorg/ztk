proc bgerror m {}
set ::dep 0
proc A s {if {$::dep>6||[incr ::cnt]>400} return; incr ::dep; catch {uplevel #0 $s}; incr ::dep -1}
puts S54; flush stdout; set ::cnt 0; set ::dep 0; foreach a [after info] {after cancel $a}; eval destroy [winfo children .]; foreach b [bind T] {bind T $b {}}
A {frame .a}
A {frame .b}
A {button .a.c}
A {button .b.d}
A {menubutton .a.c.e}
A {toplevel .t}
A {ttk::combobox .t.f}
A {place .a.c.e -x 3 -y 4 -relwidth .5}
A {grid propagate .t 0}
A {grid .a.c -row 1 -column 2 -sticky nsew}
A {bind .t.f <Unmap> {+A {labelframe .b}; break}}
A {bind .a.c <Enter> {A {tkwait variable ::v}; }}
A {bind .b <<TraverseIn>> {A {event generate .a.c.e <Key-a> -when head}; }}
A {bind .t.f <Button-1> {A {focus .b.d}; }}
A {bind .a.c.e <Key-a> {+A {place .a.c.e -x 3 -y 4 -relwidth .5 -in .t}; }}
A {bind T <ButtonRelease-1> {A {event generate .t <Visibility> -when head}; }}
A {bind .a <Unmap> {A {focus .t}; }}
A {bind .a.c <FocusIn> {+A {after 1 {event generate .t.f <Motion> -x 23 -y 30}}; break}}
after 50 {set ::v 1}
A {grid .a -row 1 -column 2 -sticky nsew}
A {destroy .a}
A {bind T <Key-a> {}}
A {pack propagate .b.d 0}
A {event generate .b.d <<NoManagedChild>> -when head}
A {update}
A {pack .a -side left}
A {pack .a.c}
A {destroy .b.d}
A {grab -global .a.c.e}
A {grab release .b}
A {update idletasks}
A {grab release .t.f}
A {ttk::frame .a}
A {tkwait window .t.f}
A {update}
A {event generate .a.c <Activate>}
A {destroy .b.d}
A {bind .a.c.e <FocusOut> {}}
A {grid .a.c.e -row 1 -column 2 -sticky nsew}
A {bindtags .a.c.e {}}
A update
puts DONE;exit
