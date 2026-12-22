proc D m {puts $m; destroy .t}
text .t; pack .t; .t insert end ab; .t mark set m 1.1
proc X args {puts "$args exists=[winfo exists .t]"; destroy .t}
.t dump -all -command X 1.0 end; exit
