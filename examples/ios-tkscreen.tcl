# A Tk window under a native navigation bar of iOS: a chart on a Tk canvas,
# and a Tk button that opens a native screen. docs/commands/ios/tkscreen.md shows
# it. Run it in the iOS Simulator:
#
#   ztk --ios examples/ios-tkscreen.tcl
# ztk only: it uses the iOS screens of ztk::ios. tests/shots.sh does not run it in wish.

# The Tk part: a frame inside the insets, with a canvas and a button.
ttk::frame .main -padding 16
canvas .main.chart -height 220 -highlightthickness 0
ttk::button .main.details -text "Show the numbers" -command showNumbers
pack .main.chart -fill x
pack .main.details -pady 16
pack .main -fill both -expand 1
set values {40 75 55 90 65}
proc draw {} {
    .main.chart delete all
    set w [winfo width .main.chart]
    set n [llength $::values]
    set bw [expr {$w / ($n * 2.0)}]
    foreach v $::values i [lsearch -all $::values *] {
        set x [expr {$bw / 2 + $i * 2 * $bw}]
        .main.chart create rectangle $x [expr {210 - $v * 2}] [expr {$x + $bw}] 210 -fill #0a84ff -outline ""
    }
}
bind .main.chart <Configure> draw
bind . <<Insets>> {
    set i [tk insets .]
    pack configure .main -padx [list [dict get $i left] [dict get $i right]] -pady [list [dict get $i top] [dict get $i bottom]]
}

# The native part: the Tk window as the first screen of a navigation stack.
set tkScreen [ztk::ios::TkScreen new -title Chart]
set nav [ztk::ios::NavigationStack new $tkScreen]
ztk::ios::app root $nav

proc showNumbers {} {
    set numbers [ztk::ios::Screen new -title Numbers]
    foreach v $::values { $numbers add label -text $v -font title2 }
    $::tkScreen push $numbers
}
