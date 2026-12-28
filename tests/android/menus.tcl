# The app of tests/android-menus.sh: a menu button and a menu bar with
# native menus. Each command and each -postcommand writes a line to the
# log, and the positions of the button and of the bar go to the log.
menu .bar -tearoff 0
.bar add cascade -label File -menu .bar.file
menu .bar.file -tearoff 0
.bar.file add command -label Quit -command {puts "ztk-test: quit"}
. configure -menu .bar

set bold 0
set size small
ttk::menubutton .mb -text Format -menu .mb.m
menu .mb.m -tearoff 0 -postcommand {puts "ztk-test: post"}
.mb.m add command -label Open -command {puts "ztk-test: open"}
.mb.m add checkbutton -label Bold -variable bold -command {puts "ztk-test: bold $bold"}
.mb.m add separator
.mb.m add radiobutton -label Small -variable size -value small -command {puts "ztk-test: size $size"}
.mb.m add radiobutton -label Large -variable size -value large -command {puts "ztk-test: size $size"}
.mb.m add separator
.mb.m add cascade -label More -menu .mb.m.more
.mb.m add command -label Off -state disabled -command {puts "ztk-test: off"}
menu .mb.m.more -tearoff 0 -postcommand {puts "ztk-test: more"}
.mb.m.more add command -label Deep -command {puts "ztk-test: deep"}
pack .mb -padx 20 -pady 40 -fill x

after 500 {
    update
    puts "ztk-test: button [winfo rootx .mb] [winfo rooty .mb] [winfo width .mb] [winfo height .mb]"
}
# The drawn bar is the top of ".", above its first child, with its first
# entry at the left. It starts below the status bar, at the top inset
# (ztk#726), so the point is in the bar below the top inset.
proc bar {} {
    update
    set top [dict get [tk insets] top]
    puts "ztk-test: bar 0 $top 60 [expr {[winfo y .mb] - 40 - $top}]"
}
bind . <<Insets>> {after 300 bar}
