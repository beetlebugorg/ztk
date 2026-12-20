# Changes small parts of a window many times, then writes its snapshot,
# a whole draw of the last scene, to the file of argv for
# tests/x11-damage.sh to compare with the X window.
wm geometry . 300x200+0+0
. configure -background #ffffff
label .a -text one -background #ffffff
label .b -text two -background #ffffff
place .a -x 20 -y 20
place .b -x 200 -y 150
update
set cols {#cc3300 #0033cc #339933 #ffcc00 #111111}
for {set i 0} {$i < 40} {incr i} {
    .a configure -text "n $i" -background [lindex $cols [expr {$i % 5}]]
    if {$i % 3 == 0} { .b configure -foreground [lindex $cols [expr {($i + 2) % 5}]] }
    place .a -x [expr {20 + $i * 3}] -y 20
    after 20
    update
}
after 300
update
set fh [open [lindex $argv 0] wb]
puts -nonewline $fh [binary decode base64 [ztk::snapshot .]]
close $fh
puts ready
flush stdout
after 3000 exit
vwait forever
