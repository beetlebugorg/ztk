# The window of tests/x11-scale.sh: 200x100 logical pixels. It prints
# the place of each click and its size, and ends when the file argv 0
# exists.
set stop [lindex $argv 0]
wm title . "ztk scale"
wm geometry . 200x100
bind . <ButtonPress-1> {puts "click %x %y"}
proc wait {} {
    global stop
    if {[file exists $stop]} {
        puts "size [winfo width .] [winfo height .]"
        exit
    }
    after 100 wait
}
wait
