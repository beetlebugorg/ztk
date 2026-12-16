# The app of the image of `zig build pi` (ztcl#2440): a window of
# 800 by 480 pixels with a label and a button on a plain background.
# tests/pi/qemu.tcl compares a picture of QEMU with the headless picture.
. configure -background #204060
label .l -text "ztk on bare metal" -font {Inter 28} -foreground white -background #204060
button .b -text "Press"
pack .l -pady 60
pack .b
puts "ztk: the window is up"
