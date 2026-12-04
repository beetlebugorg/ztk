# The edit of one block of an outline with the native views of iOS: a
# text view with a row of buttons over the keyboard, Outdent, Indent, and
# Done. docs/commands/ios/textview.md shows it. Run it in the iOS Simulator:
#
#   ztk --ios examples/ios-note.tcl
# ztk only: it uses the iOS screens of ztk::ios. tests/shots.sh does not run it in wish.

oo::class create Block {
    superclass ztk::ios::Screen
    variable level status view
    constructor {} {
        next -title Block
        set level 0
        set status [my add label -text "Level 0" -font footnote -color secondaryLabel]
        set view [my add textview -text "Water the plums before the heat of the day." \
            -accessory {Outdent Indent Done} -accessorycommand [list [self] key]]
        # The keyboard opens when the screen shows.
        after 600 [list $view focus]
    }
    method key {view label} {
        switch -- $label {
            Indent { incr level }
            Outdent { if {$level > 0} { incr level -1 } }
            Done { $view blur; return }
        }
        $status configure -text "Level $level"
    }
}
ztk::ios::app root [ztk::ios::NavigationStack new [Block new]]
