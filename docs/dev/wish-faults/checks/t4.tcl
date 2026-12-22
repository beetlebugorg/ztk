text .t; pack .t; .t insert end abc; frame .t.f; bind .t.f <Destroy> {.t insert 1.0 Q}; .t window create 1.1 -window .t.f; .t delete 1.1; puts [.t get 1.0 end-1c]
flush stdout
