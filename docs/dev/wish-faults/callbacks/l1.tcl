listbox .l; .l insert end a b c
trace add variable listvarname1 write {.l configure -listvariable otherothername1 ;#}
puts [catch {.l configure -listvariable listvarname1} r]:$r
puts [.l cget -listvariable]
puts [info vars other*]
puts [trace info variable otherothername1]
puts [trace info variable listvarname1]
set otherothername1 {x y}
puts [.l get 0 end]
puts [lsearch -all -inline [info globals] *list*]
