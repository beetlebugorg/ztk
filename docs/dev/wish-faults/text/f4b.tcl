text .t; pack .t; .t insert end "one\ntwo\nthree"; .t configure -startline 2 -endline 2
focus -force .t; update
foreach k {Up Down Left Right Home End Prior Next BackSpace Delete x Return Control-Home Control-End Shift-Up} {event generate .t <$k>; update; puts -nonewline "$k "}; puts [list [.t get 1.0 end]];exit
