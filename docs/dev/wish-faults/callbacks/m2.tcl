menu .m -tearoff 0
trace add variable v2 read {.m delete 0 end; set z [string repeat Q 10] ;#}
puts [catch {.m add checkbutton -label one -variable v2 -offvalue offoffoff} r]:$r
puts [catch {set ::v2} r]:$r
