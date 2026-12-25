# The test app of tests/macos-place.sh: the screen, the place, and the zoom
# of a window. It prints one line for each step.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
proc step {name} {
    update
    after 700 {set ::next 1}
    vwait ::next
    puts "$name [wm geometry .t] [wm state .t] [wm attributes .t -zoomed]"
}
puts "screen [winfo screenwidth .]x[winfo screenheight .]"
toplevel .t -width 300 -height 200
wm geometry .t 300x200+400+150; step placed
wm geometry .t +60+240; step moved
wm geometry .t 360x250; step grown
wm state .t zoomed; step zoomed
wm state .t normal; step normal
wm resizable .t 0 0; wm attributes .t -topmost 1; step fixed
exit
