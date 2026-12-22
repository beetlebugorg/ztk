menu .m -tearoff 0
trace add variable v1 write {.m delete 0 end ;#}
.m insert 0 radiobutton -label one -variable v1 -value x
puts ok1
.m add checkbutton -label a -variable w; 
trace add variable w write {.m delete 0 end ;#}
puts [catch {.m entryconfigure 0 -variable w2} r]:$r
.m add checkbutton -label a
trace add variable w3 write {.m delete 0 end ;#}
puts [catch {.m entryconfigure end -variable w3 -offvalue zz} r]:$r
trace add variable w4 write {destroy .m ;#}
puts [catch {.m add checkbutton -label q -variable w4} r]:$r
puts end
