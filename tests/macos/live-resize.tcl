# A window for tests/macos-live-resize.sh: a grid of buttons that fills
# it, so each frame of a drag of the edge has a new layout.
wm geometry . 600x400
for {set i 0} {$i < 12} {incr i} {
    button .b$i -text "Button $i"
    grid .b$i -row [expr {$i / 3}] -column [expr {$i % 3}] -sticky nsew -padx 4 -pady 4
}
grid columnconfigure . {0 1 2} -weight 1
grid rowconfigure . {0 1 2 3} -weight 1
after 8000 exit
