# A window at 120 90 that answers the questions of tests/x11-place.sh. The
# argument is the folder of the files `ask` and `answer`.
set dir [lindex $argv 0]
wm title . "ztk place"
wm geometry . 300x200+120+90
proc serve {} {
    after 50 serve
    if {![file exists $::dir/ask]} return
    set f [open $::dir/ask]
    set script [read $f]
    close $f
    file delete $::dir/ask
    if {[string trim $script] eq "exit"} exit
    if {[catch {uplevel #0 $script} result]} { set result "error: $result" }
    set f [open $::dir/part2 w]
    puts $f $result
    close $f
    file rename $::dir/part2 $::dir/answer
}
serve
