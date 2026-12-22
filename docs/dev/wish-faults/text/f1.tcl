text .t; pack .t; .t insert end "a\nb\nc\nd"
frame .t.f; bind .t.f <Destroy> {.t delete 1.0 end}
.t window create 3.1 -window .t.f
.t delete 3.0 3.2
puts ok; exit
