menu .m -tearoff 0
trace add variable v1 write {.m delete 0 end;#}
puts [catch {.m add checkbutton -label one -variable v1 -offvalue off} r]:$r
puts alive
