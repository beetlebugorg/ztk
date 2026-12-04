# A tab screen with the native views of Android: a tab with a navigation
# stack of notes, and a tab of settings. docs/commands/android/tabscreen.md shows it.
# Run it on a phone or in the emulator:
#
#   ztk --android examples/android-tabs.tcl
# ztk only: it uses the Android screens of ztk::android. tests/shots.sh does not run it in wish.

oo::class create Notes {
    superclass ztk::android::ListScreen
    variable notes
    constructor {} {
        set notes {{Shopping list} {Ideas for the garden} {Books to read}}
        next -title Notes
    }
    method rows {section} { llength $notes }
    method cell {section row cell} {
        $cell configure -text [lindex $notes $row] -symbol note.text -accessory disclosure
    }
    method select {section row} {
        set note [ztk::android::Screen new -title [lindex $notes $row]]
        $note add label -text "A note of the list."
        my push $note
    }
}

set settings [ztk::android::Screen new -title Settings]
set row [$settings add stack -axis horizontal -spacing 12]
$row add label -text "Sync with the cloud"
$row add switch -on 1

set tabs [ztk::android::TabScreen new]
$tabs add [ztk::android::NavigationStack new [Notes new]] -title Notes -symbol note.text
$tabs add [ztk::android::NavigationStack new $settings] -title Settings -symbol gear
ztk::android::app root $tabs
