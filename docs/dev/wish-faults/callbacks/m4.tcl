menu .m -tearoff 0
set v3 1
.m add checkbutton -label one -variable v3 -onvalue onononon -offvalue offoffof
.m add checkbutton -label two -variable v3 -onvalue onononon -offvalue offoffof
trace add variable v3 read {.m delete 0 end ;#}
.m post 10 10
update
puts posted
update
puts [.m index end]
