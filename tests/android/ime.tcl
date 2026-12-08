# The app of tests/android-ime.sh: an entry with the focus, and a log
# line with its text each half second, which the test reads.
entry .e -font {TkDefaultFont 20}
pack .e -fill x -padx 20 -pady 80
focus .e
proc tick {} {
    puts "ime: entry {[.e get]} cursor [.e index insert]"
    after 500 tick
}
tick
