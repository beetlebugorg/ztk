# The sample of ztk::badge on its reference page and in the search (tools/samples.tcl).
# size: 300x70
ztk::badge .a -text Neutral
ztk::badge .b -text New -tone accent
ztk::badge .c -text Restart -tone warning
ztk::badge .d -text Failed -tone danger
pack .a .b .c .d -side left -padx 6 -pady 20
