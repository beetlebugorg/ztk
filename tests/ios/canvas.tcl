# The second app of tests/ios-sim.sh: a canvas that fills the window in
# landscape at a zoom of 2. Each press of button 1 and each finger prints
# its point in the canvas, so the test checks the coordinates of a tap
# under the rotation and the zoom.
wm attributes . -orientation landscape -zoom 2
canvas .c -highlightthickness 0 -background #203040
pack .c -fill both -expand 1
bind .c <ButtonPress-1> {puts "ztk-ios: press %x %y"}
bind .c <ButtonRelease-1> {puts "ztk-ios: release %x %y"}
bind .c <<TouchBegan>> {puts "ztk-ios: finger %d %x %y"}
bind . <Configure> {
    if {"%W" eq "."} {puts "ztk-ios: size [winfo width .]x[winfo height .] [tk insets .]"}
}
after 500 {puts "ztk-ios: ready"}
