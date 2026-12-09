# The window of the page Themes (docs/themes.md): tabs, fields, check
# boxes, radio buttons, ranges, a list, and the three kinds of button.
# tools/site-prepare.tcl draws it in each theme of ztk::style themes.
wm title . "Settings"
set opt(sound) 1
set opt(hints) 0
set opt(speed) normal
set opt(volume) 60
ttk::frame .f -padding 8
pack .f -fill both -expand 1
ttk::notebook .f.nb
set g [ttk::frame .f.nb.game -padding 8]
.f.nb add $g -text "Game"
.f.nb add [ttk::frame .f.nb.files -padding 8] -text "Files"
.f.nb add [ttk::frame .f.nb.keys] -text "Keys" -state disabled
ttk::label $g.nl -text "Name"
ttk::entry $g.name -width 14
$g.name insert 0 "Player 1"
ttk::checkbutton $g.sound -text "Sound" -variable opt(sound)
ttk::checkbutton $g.hints -text "Hints" -variable opt(hints)
ttk::radiobutton $g.slow -text "Slow" -variable opt(speed) -value slow
ttk::radiobutton $g.normal -text "Normal" -variable opt(speed) -value normal
ttk::scale $g.vol -from 0 -to 100 -variable opt(volume)
ttk::progressbar $g.xp -value 70
grid $g.nl $g.name - - -sticky w -pady 2
grid $g.sound $g.hints $g.slow $g.normal -sticky w -pady 2 -padx {0 6}
grid $g.vol - $g.xp - -sticky we -pady 4
grid columnconfigure $g {0 2} -weight 1
listbox .f.nb.files.list -height 4
foreach s {"Slot 1  Harbor" "Slot 2  Forest" "Slot 3  Tower" "Slot 4  empty"} {
    .f.nb.files.list insert end $s
}
pack .f.nb.files.list -fill both -expand 1
ttk::frame .f.b
ttk::button .f.b.del -text "Delete"
ztk::class .f.b.del add danger
ttk::button .f.b.cancel -text "Cancel"
ttk::button .f.b.save -text "Save" -default active
pack .f.b.save .f.b.cancel -side right -padx {6 0}
pack .f.b.del -side left
pack .f.b -side bottom -fill x -pady {8 0}
pack .f.nb -fill both -expand 1
