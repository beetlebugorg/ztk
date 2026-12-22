frame .a; pack .a; proc bgerror m {puts "f11 bgerror $m"}; update
bind .a <<E>> {error oops}; event generate .a <<E>>; puts "f11 after generate"; update
exit
