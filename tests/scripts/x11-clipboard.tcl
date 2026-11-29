# One side of the clipboard test of tests/x11-clipboard.sh. "set N"
# puts a text of N characters on the clipboard and stays until the file argv 2
# exists. "get N" reads the clipboard and checks it against the same text.
lassign $argv mode n stop
wm title . "ztk clipboard $mode"
set text ""
set i 0
while {[string length $text] < $n} {
    append text "line [incr i] é中\n"
}
set text [string range $text 0 [expr {$n - 1}]]
if {$mode eq "set"} {
    clipboard clear
    clipboard append $text
    puts "set [string length $text]"
    proc wait {} {
        global stop
        if {[file exists $stop]} {exit}
        after 100 wait
    }
    wait
} else {
    after 200 {
        set got [clipboard get]
        puts "get [string length $got] [expr {$got eq $text}]"
        exit
    }
}
