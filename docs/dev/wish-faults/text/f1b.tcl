text .t; pack .t; .t insert end "abc"
frame .t.f; bind .t.f <Destroy> {.t insert 1.0 Q}
.t window create 1.1 -window .t.f
.t delete 1.1
puts [list [.t get 1.0 1.end] [.t dump -window 1.0 end] [.t index 1.end]]; exit
