# The test app of tests/ios-a11y.sh: Tk widgets for VoiceOver. The
# backend writes the elements of the Tk view 2.5 s after the start and
# activates the element "Water", which presses the button.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

proc say {text} { puts "ztk-ios: $text"; flush stdout }
ttk::frame .f -padding 20
ttk::label .f.title -text "Plants"
ttk::button .f.water -text "Water" -command { say pressed }
ttk::checkbutton .f.daily -text "Daily" -variable daily
set daily 1
ttk::entry .f.name -textvariable name
set name "Fern"
ttk::button .f.off -text "Off" -state disabled
pack .f.title .f.water .f.daily .f.name .f.off -anchor w -pady 6
pack .f -fill both -expand 1
bind . <<Insets>> {
    set i [tk insets .]
    pack configure .f -padx [list [dict get $i left] [dict get $i right]] -pady [list [dict get $i top] [dict get $i bottom]]
}
after 4000 { say ready }
