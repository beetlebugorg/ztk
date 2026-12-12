# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Prints the size of the snapshot of a canvas of 200x120 at the first
# update, and the screen size in logical pixels (tests/wayland-scale.sh).
canvas .c -width 200 -height 120 -highlightthickness 0
pack .c
update
set img [image create photo -data [ztk::snapshot .c]]
puts "snapshot [image width $img]x[image height $img]"
puts "screen [winfo screenwidth .]x[winfo screenheight .]"
exit
