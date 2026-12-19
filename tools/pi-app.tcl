# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Writes the app zip of an image of TclOS (`zig build pi -Dpi-app=ZIP`)
# from the folder of an app, such as examples/workshop (ztcl#2530).
#
#   ztk --headless --allow file,channels,exec,clock,event tools/pi-app.tcl FOLDER OUT.zip ?ALLOW?
#
# The zip holds each file of FOLDER and the manifest `.ztcl/manifest`:
# the script main.tcl, the capabilities ALLOW (default
# clock,event,socket,channels), and ztk. When FOLDER has art/make.tcl,
# the tool runs it first, at 224 pixels, so the board draws no icon at
# its first start. The zip holds the pictures and not make.tcl. The tool
# works in a copy of FOLDER and removes the copy at the end.

if {[llength $argv] ni {2 3}} {
    puts stderr "usage: ztk --headless --allow file,channels,exec,clock,event tools/pi-app.tcl FOLDER OUT.zip ?ALLOW?"
    exit 2
}
lassign $argv src out allow
if {$allow eq ""} { set allow clock,event,socket,channels }
set src [file normalize $src]
set out [file normalize $out]
if {![file exists [file join $src main.tcl]]} {
    puts stderr "pi-app: $src has no main.tcl"
    exit 1
}

set tmp [file join [file dirname $out] .pi-app-[pid]]
file delete -force $tmp
file copy $src $tmp
try {
    set make [file join $tmp art make.tcl]
    if {[file exists $make]} {
        exec [info nameofexecutable] --headless --allow file,channels,clock,event \
            [file join $src art make.tcl] [file join $tmp art] 224
        file delete $make
    }
    file mkdir [file join $tmp .ztcl]
    set f [open [file join $tmp .ztcl manifest] w]
    puts $f "script main.tcl\nallow $allow\nztk"
    close $f
    file delete -force $out
    zipfs mkzip $out $tmp $tmp
    puts "pi-app: $out"
} finally {
    file delete -force $tmp
}
