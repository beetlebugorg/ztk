# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# An order form: the window of the examples of the visual diff.
# A widget that grid moves goes to its new place at once, with no slide
# of 120 ms, so a picture after `update` shows the new layout.
ztk::animate reduce 1
wm title . Order
frame .f -padx 12 -pady 10
pack .f -fill both
label .f.title -text "New order" -font {Helvetica 13 bold}
grid .f.title -columnspan 2 -sticky w -pady {0 6}
foreach {row name value} {1 Item "Desk lamp" 2 Quantity 2 3 Price 39.00} {
    label .f.l$row -text $name
    entry .f.e$row -width 14
    .f.e$row insert 0 $value
    grid .f.l$row .f.e$row -sticky w -pady 2
}
button .f.save -text Save
grid .f.save -column 1 -sticky e -pady {8 0}
