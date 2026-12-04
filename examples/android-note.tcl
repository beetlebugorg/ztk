# The edit of one block of an outline with the native views of Android: a
# text view with a row of buttons over the keyboard, Outdent, Indent, and
# Done. docs/commands/android/textview.md shows it. Run it on a phone or
# in the emulator:
#
#   ztk --android examples/android-note.tcl
# ztk only: it uses the Android screens of ztk::android. tests/shots.sh does not run it in wish.

oo::class create Block {
    superclass ztk::android::Screen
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
ztk::android::app root [ztk::android::NavigationStack new [Block new]]
