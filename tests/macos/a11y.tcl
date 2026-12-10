# The test app of tests/macos-a11y.sh: Tk widgets for VoiceOver.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

wm title . "Plants"
ttk::frame .f -padding 20
ttk::label .f.title -text "Plants"
ttk::button .f.water -text "Water" -command { puts pressed; flush stdout }
ttk::checkbutton .f.daily -text "Daily" -variable daily
set daily 1
ttk::entry .f.name -textvariable name
set name "Fern"
ttk::button .f.off -text "Off" -state disabled
pack .f.title .f.water .f.daily .f.name .f.off -anchor w -pady 6
pack .f -fill both -expand 1
