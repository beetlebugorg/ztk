menu .m -tearoff 0
set v3 1
.m add checkbutton -label one -variable v3 -onvalue onononon -offvalue offoffof
trace add variable v3 read {.m delete 0 end ;#}
puts [catch {.m invoke 0} r]:$r
trace remove variable v3 read {.m delete 0 end ;#}
puts [catch {set ::v3} r]:$r
