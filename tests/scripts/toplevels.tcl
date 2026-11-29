# Two toplevels on Wayland: the second one gets the keys after a focus
# change of the compositor, and its title, its close request, and its
# destroy reach the compositor. The commands come from the file argv 0.
set cmd [lindex $argv 0]
wm title . "ztk main"
ttk::entry .e
pack .e -padx 20 -pady 20
toplevel .t
wm title .t "ztk second"
ttk::entry .t.e
pack .t.e -padx 20 -pady 20
focus .e
bind .t <FocusIn> {if {"%W" eq ".t"} {puts "focus .t"; focus .t.e}}
bind .t.e <FocusIn> {puts "focus .t.e"}
wm protocol .t WM_DELETE_WINDOW {puts "close .t"}
proc poll {} {
    global cmd
    if {[file exists $cmd]} {
        set f [open $cmd]; set c [string trim [read $f]]; close $f
        file delete $cmd
        switch -- $c {
            report {puts "main=[.e get] second=[.t.e get]"}
            destroy {destroy .t; puts "destroyed [winfo exists .t]"}
            quit {exit}
        }
    }
    after 100 poll
}
poll
