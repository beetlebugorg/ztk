# A list screen with a search field, with the native views of Android.
# A list of Android has no reorder of its rows: -editing keeps its value,
# and move runs only from a script. docs/platforms/android/features.md
# shows it. Run it on a phone or in the emulator:
#
#   ztk --android examples/android-names.tcl
# ztk only: it uses the Android screens of ztk::android. tests/shots.sh does not run it in wish.

oo::class create Names {
    superclass ztk::android::ListScreen
    variable all shown
    constructor {} {
        set all {Ada Alan Grace Linus Barbara Edsger}
        set shown $all
        # A search field under the title, and the handles to drag a row.
        next -title Names -search 1 -editing 1
    }
    method rows {section} { llength $shown }
    method cell {section row cell} {
        $cell configure -text [lindex $shown $row] -symbol person
    }
    # The rows that have the text of the search field.
    method search {text} {
        set shown [lsearch -all -inline -nocase -glob $all *$text*]
        my reload
    }
    # A row moves only while the list shows each name.
    method movable {section row} { expr {[llength $shown] == [llength $all]} }
    method move {fromSection fromRow toSection toRow} {
        set name [lindex $all $fromRow]
        set all [linsert [lreplace $all $fromRow $fromRow] $toRow $name]
        set shown $all
    }
}
ztk::android::app root [ztk::android::NavigationStack new [Names new]]
