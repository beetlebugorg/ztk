toplevel .t; wm geometry .t 60x60+600+10; update; puts "[winfo geometry .t] [winfo x .t] [winfo y .t] [winfo rootx .t]"
wm geometry . 100x100+30+40; update;  puts "[winfo geometry .] [winfo x .] [winfo y .] [winfo rootx .]"
bind .t <Configure> {puts "%W %x %y %w %h"}; wm geometry .t +70+80; update; wm geometry .t 80x80; update;puts "[winfo geometry .t]"
exit
