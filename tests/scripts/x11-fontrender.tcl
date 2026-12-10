# The window of tests/x11-fontrender.sh: black text on white, 200x100
# logical pixels. It prints its size at the end, and ends when the file
# argv 0 exists.
set stop [lindex $argv 0]
wm title . "ztk fontrender"
wm geometry . 200x100
. configure -background white
label .l -text "Hamburg" -font {Helvetica 20} -foreground black -background white -borderwidth 0 -highlightthickness 0
place .l -x 10 -y 10
proc wait {} {
    global stop
    if {[file exists $stop]} {
        puts "size [winfo width .] [winfo height .]"
        exit
    }
    after 100 wait
}
wait
