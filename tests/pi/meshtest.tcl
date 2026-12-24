# Measures how fast the V3D of a Pi Zero 2 W draws the shapes of a chart
# (`tclos::gpu meshtest`), and shows the numbers. Beside this script in the
# app zip lies chart.mesh; src/render/gpu/meshtest.zig has its form.
. configure -background #204060
label .l -text "The GPU draws the chart of Annapolis" -font {Inter 22} -foreground white -background #204060
label .r -text "" -font {Inter 16} -justify left -foreground white -background #204060
pack .l -pady 20
pack .r -padx 20

set here [file dirname [info script]]
proc measure {} {
    set f [open [file join $::here chart.mesh] rb]
    set data [read $f]
    close $f
    set r [tclos::gpu meshtest $data]
    puts "meshtest $r"
    set text ""
    foreach {name value} $r { append text "$name: $value\n" }
    .r configure -text $text
    tell $r
}
# The Wi-Fi can be late, so the numbers go out each second.
proc tell {r} {
    catch {tclos::publish "meshtest $r"}
    after 1000 [list tell $r]
}
after 3000 measure
