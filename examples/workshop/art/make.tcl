# Draws the art of each built-in program (lib/art.tcl) at SIZE pixels
# into the folder OUT, so a first start loads it and draws no pixel.
# `zig build workshop-art` runs it into share/ztk/workshop/art:
#
#   ztk --headless --allow file,channels,clock,event examples/workshop/art/make.tcl OUT SIZE
lassign $argv out size
if {$size eq ""} { set size 224 }
file mkdir $out
set here [file dirname [file normalize [info script]]]
namespace eval ::workshop::store { variable dir "" }
source [file join $here .. lib art.tcl]
set ::workshop::art::masters ""
foreach kind $::workshop::art::kinds {
    set img [::workshop::art::image $kind $size]
    while {[llength $::workshop::art::queue]} update
    $img write [file join $out $kind.png] -format png
    puts "$kind.png"
}
exit
