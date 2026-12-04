# The form of tests/serve.mjs: an entry, a check button, two radio
# buttons, a button, and labels, in pack and grid. Each change of a
# variable prints a line, so the test reads the state of the script.
# SPDX-License-Identifier: BSD-2-Clause
wm title . "Sign in"
set name ""
set remember 1
set plan basic
set msg "Type a name"
set clicks 0
foreach v {name remember plan msg clicks} {
    trace add variable $v write [list apply {{v args} {
        upvar #0 $v x
        puts "var $v=$x"
        flush stdout
    }} $v]
}
ttk::label .title -text "Sign in" -font {TkDefaultFont 16}
pack .title -side top -anchor w -padx 8 -pady {8 0}
ttk::frame .f -padding 8
pack .f -side top -fill both -expand 1
ttk::label .f.l -text "Name:" -underline 0
ttk::entry .f.e -textvariable name
ttk::checkbutton .f.c -text "Remember me" -variable remember
ttk::radiobutton .f.r1 -text Basic -variable plan -value basic
ttk::radiobutton .f.r2 -text Pro -variable plan -value pro
ttk::button .f.b -text "Sign in" -command {set msg "Hello, $name ($plan)"; incr clicks}
ttk::button .f.off -text "Off" -state disabled -command {incr clicks}
ttk::label .f.m -textvariable msg
grid .f.l .f.e -sticky w -padx 4 -pady 4
grid .f.c - -sticky w
grid .f.r1 .f.r2 -sticky w
grid .f.b .f.off -pady 6
grid .f.m - -sticky ew
grid columnconfigure .f 1 -weight 1
# A timer changes the page with no event of the browser.
after 300 {set msg "Ready"}
puts "ready"
flush stdout
