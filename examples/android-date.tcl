# A reminder with the date pickers of Android: a calendar in the page, and a
# compact field of the time. docs/commands/android/datepicker.md shows it.
# Run it on a phone or in the emulator:
#
#   ztk --android examples/android-date.tcl
# ztk only: it uses the Android screens of ztk::android. tests/shots.sh does not run it in wish.

set screen [ztk::android::Screen new -title Reminder]
$screen add label -text "Water the plants" -font headline
set day [$screen add datepicker -style inline -command picked]
set row [$screen add stack -axis horizontal -spacing 12]
$row add label -text "Time"
set time [$row add datepicker -mode time -command picked]
# -date is a number of seconds since 1970, as clock seconds gives.
proc picked {picker} {
    puts "picked [$picker cget -date]"
}
ztk::android::app root [ztk::android::NavigationStack new $screen]
