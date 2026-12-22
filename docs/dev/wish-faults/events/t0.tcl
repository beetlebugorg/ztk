puts [info patchlevel],$tk_patchLevel
frame .a -width 50 -height 30; pack .a; update
puts [winfo geometry .],[winfo geometry .a]
event generate .a <Key-a>
exit
