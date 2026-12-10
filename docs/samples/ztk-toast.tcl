# The sample of ztk::toast on its reference page and in the search (tools/samples.tcl).
# size: 280x120
label .l -text "Document" -fg #4b5563
pack .l -anchor w -padx 16 -pady 16
update
ztk::toast Saved -duration 600000
# A run with no animation draws the toast a few frames late, so the sample
# makes frames: each pass changes the color of the label by one step.
for {set i 0} {$i < 8} {incr i} {
    after 20 {set ::tick 1}
    vwait ::tick
    .l configure -fg [format #4b55%02x [expr {0x63 + $i % 2}]]
}
