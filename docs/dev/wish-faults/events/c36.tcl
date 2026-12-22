proc bgerror m {}
set ::dep 0
proc A s {if {$::dep>6||[incr ::cnt]>400} return; incr ::dep; catch {uplevel #0 $s}; incr ::dep -1}
A {bind all <<NoManagedChild>> {+A {destroy .b.d}; break}}
after 50 {set ::v 1}
A {bind T <<TraverseIn>> {}}
A {ttk::treeview .t}
A {bind all <Unmap> {A {wm geometry . 83x225}; }}
A {bind all <Destroy> {set zz [info level]; A {wm manage .b; incr ::mm}; puts "D %W [wm stackorder .]"; break}}
A {raise .b}
A {pack .a.c -expand 1 -fill both}
A {place forget .a.c.e}
A {bind all <Configure> {A {update idletasks}; }}
A {place .a.c.e -x 3 -y 4 -relwidth .5 -in .a.c.e}
A {after idle {event generate .b <Destroy>}}
puts S14; flush stdout; set ::cnt 0; set ::dep 0; foreach a [after info] {after cancel $a}; eval destroy [winfo children .]; foreach b [bind T] {bind T $b {}}
A {menu .a}
A {after 0 {update idletasks}}
A {event generate .b.d <Double-1> -x 24 -y -3}
A {event generate .a.c <<V>>}
A {grid .a.c.e -in .b}
A {event generate .a.c <<TraverseIn>> -when tail}
A {bindtags .b {}}
A {event generate .a <Button-1> -x 59 -y 14 -when tail}
A {pack .a -expand 1 -fill both}
A {grid .b}
A {destroy .a.c.e}
A {focus .a.c}
A {update}
A {pack .a.c.e -in .t.f}
A {destroy .a.c.e}
A {ttk::panedwindow .t.f}
A {update}
puts "Q0 [wm stackorder .]"
A {pack .b -before .t}
A {place .a.c -x 3 -y 4 -relwidth .5}
A update
puts S29; flush stdout; set ::cnt 0; set ::dep 0; foreach a [after info] {after cancel $a}; eval destroy [winfo children .]; foreach b [bind T] {bind T $b {}}
A {menubutton .a}
A {frame .b}
A {spinbox .a.c}
A {frame .b.d}
A {canvas .a.c.e}
A {toplevel .t}
A {ttk::panedwindow .t.f}
A {wm geometry .t 287x30}
A {grid .a.c.e -row 1 -column 2 -sticky nsew}
A {place .b -x 3 -y 4 -relwidth .5 -in .a.c.e}
A {grid forget .t}
A {wm geometry .t 220x211}
A {pack .b.d -side left}
A {grid .a.c.e -row 1 -column 2 -sticky nsew}
A {bind .t <Leave> {A {event generate .b <<TraverseIn>>}; }}
A {bind T <MouseWheel> {+A {destroy .a}; }}
A {bind all <Visibility> {+A {destroy .t}; break}}
A {bind T <<TraverseIn>> {A {update}; }}
A {grid .t}
A {bind .t <Destroy> {}}
A {event generate .b.d <KeyRelease> -when tail}
puts "Q1 [wm stackorder .]"
A {grab -global .a.c}
A {event generate .b.d <Expose> -when head}
A {update}
A {event generate .b.d <Key> -when tail}
A update
puts "Q2 [wm stackorder .]"; puts S30; set ::cnt 0; set ::dep 0; foreach a [after info] {after cancel $a}; eval destroy [winfo children .]; foreach b [bind T] {bind T $b {}}
A {frame .a}
A {ttk::combobox .b}
A {labelframe .a.c}
A {ttk::panedwindow .b.d}
A {menubutton .a.c.e}
A {toplevel .t}
A {label .t.f}
A {place .t -x 3 -y 4 -relwidth .5 -in .a.c.e}
A {pack .b -expand 1 -fill both}
A {place .b.d -x 3 -y 4 -relwidth .5 -in .a}
A {place .b.d -x 3 -y 4 -relwidth .5}
A {place forget .b.d}
A {pack .b -side left}
A {bind all <Visibility> {A {focus .a.c}; }}
A {bind T <Leave> {A {destroy .b.d}; }}
A {bind all <Key> {+A {update}; break}}
A {bind .b <Motion> {A {event generate .a.c.e <<V>>}; }}
after 50 {set ::v 1}
A {grid .a.c.e -row 1 -column 2 -sticky nsew}
A update
exit
