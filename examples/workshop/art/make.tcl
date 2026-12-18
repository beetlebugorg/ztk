# Draws the art of each built-in program (lib/art.tcl) at 320 pixels
# into this folder, so a first start loads it and draws no pixel. Run it
# again after a change of an icon in art.tcl:
#
#   ztk --headless --allow file,channels,clock,event examples/workshop/art/make.tcl
set here [file dirname [file normalize [info script]]]
namespace eval ::workshop::store { variable dir "" }
source [file join $here .. lib art.tcl]
set ::workshop::art::masters ""
foreach kind $::workshop::art::kinds {
    set img [::workshop::art::image $kind 320]
    while {[llength $::workshop::art::queue]} update
    $img write [file join $here $kind.png] -format png
    puts "$kind.png"
}
exit
