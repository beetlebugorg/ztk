# A list screen with the native views of Android: two sections of fruit, a
# detail screen for each row, and a long tap on a row that deletes it after
# an alert. docs/commands/android/listscreen.md shows it. Run it on a phone or in the emulator:
#
#   ztk --android examples/android-list.tcl
# ztk only: it uses the Android screens of ztk::android. tests/shots.sh does not run it in wish.

oo::class create Fruit {
    superclass ztk::android::ListScreen
    variable names
    constructor {} {
        set names {{Apples Pears Plums} {Cherries Figs}}
        next -title Fruit
    }
    method sections {} { llength $names }
    method rows {section} { llength [lindex $names $section] }
    method title {section} { lindex {Orchard Berries} $section }
    method cell {section row cell} {
        $cell configure -text [lindex $names $section $row] -symbol leaf -accessory disclosure
    }
    method select {section row} {
        set name [lindex $names $section $row]
        set detail [ztk::android::Screen new -title $name]
        $detail add label -text "$name are in season."
        my push $detail
    }
    # A long tap on a row shows Delete in a menu.
    method actions {section row} { list {Delete destructive} }
    method swiped {section row label} { my confirm $section $row }
    # Asks before the delete.
    method confirm {section row} {
        set name [lindex $names $section $row]
        ztk::android::alert -title "Delete $name?" -message "$name leave the list." \
            -buttons {{Cancel cancel} {Delete destructive}} \
            -command [list [self] answer $section $row]
    }
    method answer {section row label} {
        if {$label ne "Delete"} return
        lset names $section [lreplace [lindex $names $section] $row $row]
        my reload
    }
}
set fruit [Fruit new]
ztk::android::app root [ztk::android::NavigationStack new $fruit]
