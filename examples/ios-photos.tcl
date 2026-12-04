# The photo picker of iOS: a button opens it, and the label shows the
# files that the user picked. docs/commands/ios/photos.md shows it.
# Run it in the iOS Simulator:
#
#   ztk --ios examples/ios-photos.tcl
# ztk only: it uses the iOS screens of ztk::ios. tests/shots.sh does not run it in wish.

set screen [ztk::ios::Screen new -title Album]
set status [$screen add label -text "No photos yet"]
set choose [$screen add button -text "Choose Photos" -command choose]
# The button appends itself to its -command.
proc choose {button} {
    ztk::ios::photos -limit 4 -command picked
}
# FILES is a list of copies in the folder ztk-photos of the app data,
# empty when the user cancels.
proc picked {files} {
    if {[llength $files] == 0} {
        $::status configure -text "No photos picked"
        return
    }
    image create photo first -file [lindex $files 0]
    $::status configure -text "[llength $files] photos, the first [image width first] by [image height first]"
}
ztk::ios::app root [ztk::ios::NavigationStack new $screen]
