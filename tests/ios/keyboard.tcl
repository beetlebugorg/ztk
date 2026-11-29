# The keyboard app of tests/ios-sim.sh. A tap on the entry gives it the
# focus, and the soft keyboard opens. The test sends text through the
# methods of UIKeyInput (ZTK_TEST_TEXT), and the app prints the text of
# the entry at each change, the key Return, and the keyboard inset.
proc say {args} {puts "ztk-ios: [join $args]"; flush stdout}
entry .e -textvariable ::text -font {-size 20}
pack .e -fill x -padx 20 -pady 120
trace add variable ::text write {apply {args {say text $::text}}}
# Return moves the focus away from the entry: the keyboard closes.
bind .e <Return> {say return $::text; focus .}
set ::kb 0
proc poll {} {
    set k [lindex [tk insets .] 9]
    if {$k != $::kb} {set ::kb $k; say keyboard $k}
    after 200 poll
}
poll
after 500 {say ready}
