# SPDX-License-Identifier: BSD-2-Clause
# Takes the pictures of the gallery of the home page with ztk::snapshot:
# each project of examples/showcase/ in the light and the dark scheme, at
# scale 2, into docs/site/shots/showcase-NAME-SCHEME.png. Run it from the
# root of the repository:
#   ztcl --allow file,channels,exec --tclsh tools/showcase-shots.tcl [ZTK]
# ZTK is the ztk program, zig-out/bin/ztk by default. For each picture
# the tool runs ZTK headless on this file with the word snap, which sources
# the project and writes the PNG of ztk::snapshot of ".".

if {[lindex $argv 0] eq "snap"} {
    lassign $argv - project out
    cd $project
    source main.tcl
    update
    set f [open $out wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
    exit
}

set ztk [file normalize [expr {[llength $argv] ? [lindex $argv 0] : "zig-out/bin/ztk"}]]
set root [pwd]
# name size flags
set shows {
    widgets 960x500 {}
    desktop 900x560 {}
    mobile  390x844 {--touch}
}
foreach {name size flags} $shows {
    foreach scheme {light dark} {
        set out [file join $root docs site shots showcase-$name-$scheme.png]
        set args [list --headless --scale 2 --size $size {*}$flags]
        if {$scheme eq "dark"} { lappend args --dark }
        exec $ztk {*}$args [info script] snap \
            [file join $root examples showcase $name] $out 2>@ stderr
        puts "$name $scheme: [file size $out] bytes"
    }
}
