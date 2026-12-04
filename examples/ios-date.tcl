# A reminder with the date pickers of iOS: a calendar in the page, and a
# compact field of the time. docs/commands/ios/datepicker.md shows it.
# Run it in the iOS Simulator:
#
#   ztk --ios examples/ios-date.tcl
# ztk only: it uses the iOS screens of ztk::ios. tests/shots.sh does not run it in wish.

set screen [ztk::ios::Screen new -title Reminder]
$screen add label -text "Water the plants" -font headline
set day [$screen add datepicker -style inline -command picked]
set row [$screen add stack -axis horizontal -spacing 12]
$row add label -text "Time"
set time [$row add datepicker -mode time -command picked]
# -date is a number of seconds since 1970, as clock seconds gives, and
# clock format shows it in the time zone of the phone.
proc picked {picker} {
    puts "picked [clock format [$picker cget -date] -format {%a %e %b %H:%M %Z}]"
}
ztk::ios::app root [ztk::ios::NavigationStack new $screen]
