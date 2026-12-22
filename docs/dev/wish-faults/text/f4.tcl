text .t; pack .t; .t insert end "one\ntwo\nthree"; .t configure -startline 2 -endline 2
puts [.t index "1.0 -2 display lines"]; exit
