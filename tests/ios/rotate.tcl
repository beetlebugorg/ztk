# The test app of tests/ios-rotate.sh: a Tk window that turns with the
# device. Its side panel goes beside or under the canvas by the shape of
# the window, in a binding of <Configure>, as the games of the Toys page
# do. Each change of the size writes a line "rotate: size", and each tap
# on the canvas a line "rotate: tap".
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

wm attributes . -orientation any
. configure -background #e5e7eb
canvas .c -background white -highlightthickness 0 -width 200 -height 150
frame .side -background #2563eb -width 100 -height 100
proc layout {} {
    set tall [expr {[winfo height .] > [winfo width .] * 1.15}]
    if {[info exists ::tall] && $::tall == $tall} return
    set ::tall $tall
    if {$tall} {
        pack .c -side top -fill both -expand 1
        pack .side -side top -fill x
    } else {
        pack .c -side left -fill both -expand 1
        pack .side -side left -fill y
    }
}
layout
bind . <Configure> {+if {"%W" eq "."} layout}
# One line for each new size, after the layout of the binding.
bind .side <Configure> {
    after 0 {puts "rotate: size [winfo width .]x[winfo height .] tall $::tall side [winfo x .side],[winfo y .side] [winfo width .side]x[winfo height .side]"}
}
bind .c <ButtonPress-1> {puts "rotate: tap %x,%y in [winfo width .c]x[winfo height .c]"}
after 14000 {puts "rotate: done"}
