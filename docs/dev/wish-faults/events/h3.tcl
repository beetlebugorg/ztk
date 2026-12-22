proc bgerror m {}
set ::dep 0
proc A s {if {$::dep>6||[incr ::cnt]>400} return; incr ::dep; catch {uplevel #0 $s}; incr ::dep -1}
puts S51; flush stdout; set ::cnt 0; set ::dep 0; foreach a [after info] {after cancel $a}; eval destroy [winfo children .]; foreach b [bind T] {bind T $b {}}
A {frame .a}
A {spinbox .b}
A {frame .a.c}
A {label .b.d}
A {ttk::entry .a.c.e}
A {toplevel .t}
A {ttk::button .t.f}
A {pack .a -in .b.d}
A {grid .b.d}
A {wm manage .b.d}
A {pack .t.f -in .b.d}
A {place .t.f -x 3 -y 4 -relwidth .5}
A {wm forget .a}
A {bind .a <Motion> {+A {wm geometry .t 24x38}; break}}
A {bind T <Enter> {A {tkwait variable ::v}; }}
A {bind T <Leave> {A {destroy .a.c.e}; }}
A {bind all <Enter> {A {event generate .t <Double-1> -x 22 -y 11 -when head}; }}
A {bind .a <<TraverseIn>> {+A {place .b -x 3 -y 4 -relwidth .5}; }}
after 50 {set ::v 1}
A {pack .a -in .t}
A {event generate .a.c <Leave>}
A {destroy .a.c}
A {destroy .b.d}
A {event generate .b.d <Visibility>}
A {focus .t}
A {pack forget .a}
A {focus -force .b}
A {bind all <Activate> {}}
A {event generate .a <Enter> -when head}
A {focus -force .b.d}
A {grab .t}
A {focus .a.c.e}
A {pack .a.c -side left}
A {destroy .a.c}
A {wm geometry . 54x33}
A {after idle {update}}
A {destroy .t.f}
A {destroy .t.f}
A {event generate .a.c <MouseWheel> -delta 120}
A {grid .b.d -row 1 -column 2 -sticky nsew}
A {destroy .b.d}
A {destroy .t.f}
A update
puts DONE;exit
