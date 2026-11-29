# The app of tests/android-life.sh: a counter that the script keeps
# through the life of the app, an entry for the soft keyboard, and a log
# line for each event and each second, which the test reads.
set n 0
label .l -text "life"
entry .e
pack .l .e -padx 20 -pady 20
proc state {} {
    global n
    return "n $n size [winfo width .]x[winfo height .] bg [.l cget -background] entry {[.e get]}"
}
proc tick {} {
    global n
    incr n
    puts "life: tick [state]"
    after 1000 tick
}
tick
foreach e {AppBackground AppForeground AppTerminate LowMemory} {
    bind . <<$e>> [list apply {{e} {puts "life: event $e [state]"}} $e]
}
bind . <Configure> {if {"%W" eq "."} {puts "life: configure %wx%h"}}
