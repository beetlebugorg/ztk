# The app of tests/ios-sim.sh: a label, a button, and a switch.
wm title . "ztk on iOS"
set count 0
set dark 0
ttk::label .title -text "ztk on iOS" -font {-size 28 -weight bold}
ttk::label .value -textvariable count -font {-size 48}
ttk::button .add -text "Add one" -command {incr count}
ttk::checkbutton .dark -text "A switch" -variable dark
pack .title .value .add .dark -padx 16 -pady 12
puts "ztk-ios: ready [winfo width .]x[winfo height .]"
