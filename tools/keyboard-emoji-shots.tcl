# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Writes the pictures of the emoji picker of the on-screen keyboard
# (ztk#2430) for docs/commands/keyboard.md, from a headless run:
#   ztk --headless --allow file tools/keyboard-emoji-shots.tcl ?OUTDIR?
# OUTDIR is docs/site/shots by default.
set out [expr {$argc > 0 ? [lindex $argv 0] : "docs/site/shots"}]
wm geometry . 800x480
ttk::label .l -text "Message"
entry .e
pack .l -side top -anchor w -padx 12 -pady {12 4}
pack .e -side top -fill x -padx 12
ztk::keyboard configure -mode on -languages {en-US de}
focus -force .e
update
proc tap {k} {
    lassign $k - x y w h
    set cx [expr {$x + $w/2}]; set cy [expr {$y + $h/2}]
    ztk::inject . touch down 1 $cx $cy
    ztk::inject . touch up 1 $cx $cy
    update
}
proc key {name} {
    foreach k [ztk::keyboard emoji keys] { if {[lindex $k 0] eq $name} { return $k } }
}
proc shot {file} {
    update
    image create photo img -data [ztk::snapshot .]
    img write [file join $::out $file] -format png
    image delete img
}
ztk::keyboard emoji open
update
# Three taps give the row of the recent emoji.
foreach i {3 12 30} { tap [lindex [ztk::keyboard emoji cells] $i] }
shot keyboard-emoji-headless-light.png
tap [key search]
foreach c {h e a r t} { tap [key $c] }
shot keyboard-emoji-search-headless-light.png
exit
