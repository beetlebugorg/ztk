# The app of tests/ios-sim.sh: a label, a button, and a switch. The
# button has a fixed place, so the taps of ZTK_TEST_TAPS hit it.
wm title . "ztk on iOS"
set count 0
set dark 0
ttk::label .title -text "ztk on iOS" -font {-size 28 -weight bold}
ttk::label .value -textvariable count -font {-size 48}
ttk::button .add -text "Add one" -command {incr count}
ttk::checkbutton .dark -text "A switch" -variable dark
place .title -x 40 -y 120
place .value -x 40 -y 180
place .add -x 100 -y 300 -width 200 -height 60
place .dark -x 100 -y 400
trace add variable count write {apply {args {puts "ztk-ios: count $::count"}}}
bind . <<Insets>> {puts "ztk-ios: insets [tk insets .]"}
puts "ztk-ios: ready [winfo width .]x[winfo height .]"
