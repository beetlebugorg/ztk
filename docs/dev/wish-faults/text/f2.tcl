text .t; pack .t; .t insert end "abc\ndef"
.t tag add mylongtagname 1.1 2.1
proc X {k v i} {puts [list $k $v $i]; .t tag delete mylongtagname}
.t dump -tag -command X 1.0 end
puts ok; exit
