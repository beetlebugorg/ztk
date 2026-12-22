button .b -bitmap info
label .lb -bitmap warning
checkbutton .c -text {A text that is long enough to wrap} -wraplength 60
radiobutton .r -text {A text that is long enough to wrap} -wraplength 60
label .l -text Name -underline 0
button .h -text Ring -highlightthickness 2 -highlightbackground #2563eb
checkbutton .s -text Sel -selectcolor #fde68a
.s select
checkbutton .o -text Off -indicatoron 0 -offrelief flat
frame .f
foreach r {raised sunken groove ridge solid} {button .f.$r -text $r -relief $r -bd 3; pack .f.$r -side left}
pack .b .lb .c .r .l .h .s .o .f
