# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Makes the pictures of the row "On the desktop" of the home page and of
# the README, with ztk only:
#
# 1. Each app (examples/NAME.tcl, or examples/NAME/main.tcl) runs on the headless backend at scale
#    2 with ZTK_FRAME=1, so the core draws the window frame of the theme
#    (Ember: the bar of the windows of the site). The run writes the
#    first frames with no animation, so the same program gives the same
#    bytes.
# 2. This script, on the headless backend at scale 1, puts the pictures
#    of the apps of one card side by side on a panel, each window with a
#    1 px line and a shadow of the theme, and writes the PNG of
#    ztk::snapshot of the panel.
#
# The pictures are desk-spreadsheet-SCHEME.png (one window) and
# desk-vector-dashboard-SCHEME.png (two windows), in light and dark.
#
#   zig-out/bin/ztk --headless --allow exec,file,channels,env tools/desk-shots.tcl ?OUT? ?ZTK?
#
# OUT is docs/site/shots by default. ZTK is the ztk program,
# zig-out/bin/ztk by default. tools/site-prepare.tcl runs it with OUT in
# the folder of the build, so the site shows pictures of the ztk of the
# build; the README shows the copies of docs/site/shots.

set root [file normalize [file join [file dirname [info script]] ..]]
set out [expr {[llength $argv] > 0 && [lindex $argv 0] ni {compose} ? [file normalize [lindex $argv 0]] : [file join $root docs site shots]}]
set ztk [expr {[llength $argv] > 1 ? [lindex $argv 1] : [file join $root zig-out bin ztk]}]

# The cards: the name of the picture, then the apps (example, height of
# its window in the picture, in pixels; 0 keeps the size of its render).
set cards {
    desk-spreadsheet {spreadsheet 0}
    desk-vector-dashboard {vector 680 dashboard 680}
}
# The commands that an app in a folder of its own needs, as PROJECTS of
# tools/pictures.py. A card with an app that needs a command that this
# ztk does not have is left out, with a line on stdout.
set needs {vector {ztk::shortcut ztk::document}}
set margin 64   ;# the space around the windows
set gap 48      ;# the space between two windows

# Renders the app NAME in the scheme SCHEME into FILE.
proc render {name scheme file} {
    global root ztk
    set args [list --headless --scale 2 --exit-after-frames 10 --screenshot $file]
    if {$scheme eq "dark"} { lappend args --dark }
    set ::env(ZTK_FRAME) 1
    set ::env(ZTK_NO_ANIMATION) 1
    # An app in a folder of its own starts from its main.tcl.
    set main [file join $root examples $name main.tcl]
    if {![file exists $main]} { set main [file join $root examples $name.tcl] }
    exec $ztk {*}$args $main 2>@1
    unset ::env(ZTK_FRAME)
}

# A photo of FILE at the height H (0: its own size). The scale is a
# whole step down with -subsample when the height asks for less than
# half, else the photo as it is: the picture stays sharp.
proc photoOf {file h} {
    set p [image create photo -file $file]
    if {$h > 0 && [image height $p] >= 2 * $h} {
        set k [expr {[image height $p] / $h}]
        set q [image create photo]
        $q copy $p -subsample $k $k
        image delete $p
        set p $q
    }
    return $p
}

# The panel of one card: each window on the background of the page, with
# a line and a shadow. Gives the PNG bytes.
proc compose {files} {
    global margin gap
    destroy .card
    frame .card -padx $margin -pady $margin
    ztk::class .card add desk-card
    set i 0
    foreach {file h} $files {
        set p [photoOf $file $h]
        frame .card.w$i
        ztk::class .card.w$i add desk-window
        label .card.w$i.img -image $p -borderwidth 0 -padx 0 -pady 0
        pack .card.w$i.img
        pack .card.w$i -side left -anchor s -padx [list [expr {$i > 0 ? $gap : 0}] 0]
        incr i
    }
    # The card is wider than the screen of --headless: the window must
    # not be cut to the screen, or the last window is a sliver (ztk#2330).
    wm maxsize . 10000 10000
    pack .card
    update
    for {set j 0} {$j < $i} {incr j} {
        if {[winfo width .card.w$j] < 200} {
            error "desk-shots: window $j of the card is [winfo width .card.w$j] pixels wide, less than 200"
        }
    }
    return [binary decode base64 [ztk::snapshot .card]]
}

if {[lindex $argv 0] eq "compose"} {
    # The second run: compose SCHEME NAME OUTFILE FILE H ?FILE H ...?
    lassign $argv - scheme name dest
    ztk::style add {
        .desk-card { background-color: var(--bg); }
        .desk-window { border: 1px solid var(--line); box-shadow: 0 12px 28px 0 var(--shade-press); }
    }
    set f [open $dest wb]
    puts -nonewline $f [compose [lrange $argv 4 end]]
    close $f
    exit
}

file mkdir $out
set tmp [file join $out .desk-tmp]
file mkdir $tmp
foreach scheme {light dark} {
    dict for {name apps} $cards {
        set lack {}
        foreach {app h} $apps {
            if {[dict exists $needs $app]} {
                foreach n [dict get $needs $app] { if {[info commands $n] eq ""} { lappend lack $n } }
            }
        }
        if {$lack ne ""} {
            puts "desk-shots: no $name-$scheme.png: this ztk has no [join [lsort -unique $lack] {, }]"
            continue
        }
        set files {}
        foreach {app h} $apps {
            set f [file join $tmp $app-$scheme.png]
            if {![file exists $f]} { render $app $scheme $f }
            lappend files $f $h
        }
        set dest [file join $out $name-$scheme.png]
        set args [list --headless --scale 1 --exit-after-frames 2]
        if {$scheme eq "dark"} { lappend args --dark }
        exec $ztk {*}$args --allow file,channels [info script] compose $scheme $name $dest {*}$files 2>@1
        puts "desk-shots: [file tail $dest]"
    }
}
file delete -force $tmp
exit
