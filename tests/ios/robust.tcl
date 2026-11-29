# The app of tests/ios-robust.sh. It prints a line for each step of the
# life of the app, each change of the size, the insets, the scheme, and
# the size of text, so the test can check them.
proc say {args} {puts "ztk-ios: [join $args]"; flush stdout}
label .l -text "ztk on iOS"
entry .e
pack .l .e -pady 20
bind . <<AppBackground>> {say background}
bind . <<AppForeground>> {say foreground}
bind . <<LowMemory>> {say low-memory}
set ::last {}
proc state {} {
    set s "[winfo width .]x[winfo height .] [tk insets .] scheme [ztk::style scheme] font [font actual TkDefaultFont -size] label [winfo reqheight .l]"
    if {$s ne $::last} {set ::last $s; say state $s}
}
bind . <Configure> {if {"%W" eq "."} state}
# The scheme and the size of text change with no Configure of `.`.
proc poll {} {state; after 200 poll}
poll
# The rotation: landscape, then portrait, then any orientation. The
# test reads the state after each turn.
after 1000 {say turn landscape; wm attributes . -orientation landscape}
after 3000 {say turn portrait; wm attributes . -orientation portrait}
after 5000 {wm attributes . -orientation any; say ready}
