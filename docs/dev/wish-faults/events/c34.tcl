proc bgerror m {}
set ::dep 0
proc A s {if {$::dep>6||[incr ::cnt]>400} return; incr ::dep; catch {uplevel #0 $s}; incr ::dep -1}
A {bind all <<NoManagedChild>> {+A {destroy .b.d}; break}}
after 50 {set ::v 1}
A {bind T <<TraverseIn>> {}}
A {ttk::treeview .t}
A {bind all <Unmap> {A {wm geometry . 83x225}; }}
A {bind all <Destroy> {A {wm manage .b}; break}}
A {bind .b <Activate> {A {update idletasks}; }}
after 50 {set ::v 1}
A {raise .b}
A {pack .a.c -expand 1 -fill both}
A {place forget .a.c.e}
A {bind all <Configure> {A {update idletasks}; }}
A {bind all <FocusIn> {A {destroy .a.c.e}; }}
A {focus .a}
A {place .a.c.e -x 3 -y 4 -relwidth .5 -in .a.c.e}
A {after idle {event generate .b <Destroy>}}
puts S14; flush stdout; set ::cnt 0; set ::dep 0; foreach a [after info] {after cancel $a}; eval destroy [winfo children .]; foreach b [bind T] {bind T $b {}}
A {menu .a}
A {toplevel .b}
A {frame .a.c}
A {menubutton .t.f}
A {grid .a -in .a.c.e}
A {grid .a -in .b.d}
A {pack .b.d -before .t}
A {bind all <KeyRelease> {+A {destroy .a.c}; }}
A {bind T <KeyRelease> {A {lower .a.c.e}; break}}
A {bind T <Motion> {A {destroy .a.c}; }}
A {bind T <<TraverseIn>> {+A {after idle {event generate .a <<NoManagedChild>> -when head}}; }}
A {ttk::button .b.d}
A {pack .a.c}
A {after idle {event generate .a.c.e <Visibility> -when tail}}
A {destroy .t}
A {bind T <ButtonRelease-1> {A {entry .b}; }}
A {bind .a.c.e <Motion> {A {focus -force .a}; break}}
A {bind .a.c <Key-a> {A {event generate .a.c <Key> -when head}; }}
A {bind all <<V>> {+A {bindtags .t {all .b .a T}}; }}
after 50 {set ::v 1}
A {update idletasks}
A {grid forget .b}
A {bind T <<V>> {}}
A {event generate .b <Destroy>}
A {event generate .a.c <Activate>}
A {destroy .a.c.e}
A {event generate .a.c <KeyRelease> -when head}
A {bindtags .b {T}}
A {destroy .t.f}
A {destroy .b}
A {grid .a -row 1 -column 2 -sticky nsew}
A {destroy .b}
A {grid propagate .t 1}
A {pack .a.c.e -side left}
A update
puts S28; flush stdout; set ::cnt 0; set ::dep 0; foreach a [after info] {after cancel $a}; eval destroy [winfo children .]; foreach b [bind T] {bind T $b {}}
A {ttk::treeview .a}
A {toplevel .b}
A {text .a.c}
A {text .b.d}
A {text .a.c.e}
A {toplevel .t}
A {ttk::entry .t.f}
A {wm manage .a.c}
A {grid .a.c.e}
A {pack .t.f}
A {place .t.f -x 3 -y 4 -relwidth .5}
A {place .a.c.e -x 3 -y 4 -relwidth .5 -in .t}
A {wm geometry .t 197x272}
A {bind .a.c <Leave> {A {bindtags .a.c.e {}}; break}}
A {bind T <Motion> {+A {destroy .a.c}; }}
A {bind .t.f <Activate> {A {destroy .a}; }}
A {bind .a.c.e <FocusOut> {+A {pack .t -in .t.f}; }}
A {bind .a.c.e <<NoManagedChild>> {+A {grid .t.f -row 1 -column 2 -sticky nsew}; break}}
A {bind T <MouseWheel> {A {label .b.d}; break}}
A {bind .a.c.e <<TraverseIn>> {A {after 1 {destroy .b}}; }}
A {bind .a <Key-a> {A {grid .t}; }}
A {bind .t <<TraverseIn>> {+A {destroy .a}; }}
after 50 {set ::v 1}
A {focus -force .a.c}
A {after 1 {event generate .a.c.e <Visibility> -when head}}
A {after 0 {update idletasks}}
A {event generate .b.d <Double-1> -x 24 -y -3}
A {bindtags .a.c.e {}}
A {destroy .a.c.e}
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
after 50 {set ::v 1}
A {event generate .a.c <Activate>}
A {grid .t}
A {bind .t <Destroy> {}}
A {event generate .b.d <KeyRelease> -when tail}
A {grab -global .a.c}
A {event generate .b.d <Expose> -when head}
A {update}
A {event generate .b.d <Key> -when tail}
A update
puts S30; flush stdout; set ::cnt 0; set ::dep 0; foreach a [after info] {after cancel $a}; eval destroy [winfo children .]; foreach b [bind T] {bind T $b {}}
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
A {grab .t}
A {focus .a.c}
A {grab -global .t}
A {bindtags .a.c {all .b .a T}}
A {bind .a.c <Key> {}}
A {destroy .a}
A {focus -force .b}
A {update}
A {ttk::scale .t.f}
A {focus -force .a.c}
A {destroy .t}
A {destroy .t}
A {update idletasks}
A {pack .a -in .t}
A {destroy .a.c}
A {destroy .t.f}
A {pack .a.c.e -expand 1 -fill both}
A {event generate .a <Visibility>}
A {wm geometry .t 217x263}
A {bind T <Map> {}}
A {grid .t}
A {grid .a.c.e -row 1 -column 2 -sticky nsew}
A update
exit
