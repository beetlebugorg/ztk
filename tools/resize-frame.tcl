# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Times the frames of a window during a resize. It makes the window of
# bench/resize.tcl with N widgets for each mode, gives the window a new
# size for each of FRAMES frames (300 by default), and prints:
#   ui: the time of `update` after `wm geometry` (p50, p99, max, in ms);
#   the stages of ZTK_FRAME_STATS on the UI thread: style (with the
#   measure of the styles), layout, paint (the display list), render
#   (the hand-over to the render thread), in us;
#   draw: the raster and the copy or the GPU submit and present of the
#   render thread, in us.
# BACKEND is x11 (a private Xvfb, the CPU renderer), wayland-cpu, or
# wayland-vulkan (a private headless sway on a render node, as in
# tests/wayland-gpu.sh). The compositor and the X server are private, so
# no window opens on the desktop of the user.
# Use: tclsh tools/resize-frame.tcl BACKEND [ztk] [N ...]
#   MODES="grid pack" FRAMES=300 NODE=/dev/dri/renderD128 PERF=1 PERF_DIR=DIR (perf record -e cycles:u)
# It needs env, timeout, and Xvfb, or sway and dbus-run-session.

set root [file dirname [file dirname [file normalize [info script]]]]
if {![llength $argv] || [lindex $argv 0] eq ""} {
    puts stderr "backend: x11, wayland-cpu, or wayland-vulkan"
    exit 2
}
set backend [lindex $argv 0]
set argv [lrange $argv 1 end]
set ztk [file join $root zig-out bin ztk]
if {[llength $argv] > 0 && [lindex $argv 0] ne ""} {set ztk [lindex $argv 0]}
set sizes [lrange $argv 1 end]
if {![llength $sizes]} {set sizes {100 1000 5000}}

proc getenv {name default} {
    global env
    if {[info exists env($name)] && $env($name) ne ""} {return $env($name)}
    return $default
}
set modes [getenv MODES "grid pack"]
set frames [getenv FRAMES 300]
set node [getenv NODE /dev/dri/renderD128]

proc slurp {path} {
    set ch [open $path rb]
    set data [read $ch]
    close $ch
    return $data
}

set tmp [file join /tmp ztkrf.[pid].[expr {int(rand() * 1000000)}]]
file mkdir $tmp
file attributes $tmp -permissions 0700
set spid ""
proc cleanup {} {
    global spid tmp
    if {$spid ne ""} {catch {exec kill $spid}}
    if {![catch {exec pgrep -f "sway -c $tmp/sway.conf"} pids]} {
        foreach p $pids {catch {exec kill $p}}
    }
    file delete -force $tmp
}

switch -- $backend {
    x11 {
        set n 97
        while {[file exists /tmp/.X11-unix/X$n]} {incr n}
        set spid [exec Xvfb :$n -screen 0 1280x1024x24 -nolisten tcp > $tmp/x.log 2>@1 &]
        set i 0
        while {![file exists /tmp/.X11-unix/X$n] && $i < 50} {after 100; incr i}
        set prefix [list env -u WAYLAND_DISPLAY DISPLAY=:$n XAUTHORITY=$tmp/none]
    }
    wayland-cpu - wayland-vulkan {
        set ch [open $tmp/sway.conf w]
        puts $ch "output HEADLESS-1 resolution 1280x1024\ndefault_border none"
        close $ch
        set spid [exec env XDG_RUNTIME_DIR=$tmp WLR_BACKENDS=headless WLR_RENDERER=gles2 \
            WLR_RENDER_DRM_DEVICE=$node WLR_LIBINPUT_NO_DEVICES=1 \
            dbus-run-session -- sway -c $tmp/sway.conf > $tmp/sway.log 2>@1 &]
        set i 0
        while {![file exists $tmp/wayland-1] && $i < 50} {after 100; incr i}
        set r cpu
        if {$backend eq "wayland-vulkan"} {set r vulkan}
        set prefix [list env -u DISPLAY XDG_RUNTIME_DIR=$tmp WAYLAND_DISPLAY=wayland-1 ZTK_RENDERER=$r]
    }
    default {
        puts stderr "unknown backend $backend"
        cleanup
        exit 2
    }
}

set ch [open $tmp/run.tcl w]
puts -nonewline $ch {lassign $argv bench mode n frames
source $bench
resizeBench $mode $n
wm geometry . 1000x700
update
set times {}
for {set i 0} {$i < $frames} {incr i} {
    set t0 [clock microseconds]
    wm geometry . [expr {900 + ($i % 60) * 5}]x[expr {650 + ($i % 40) * 4}]
    update
    lappend times [expr {[clock microseconds] - $t0}]
}
set times [lsort -integer $times]
set k [llength $times]
proc ms {us} { format %.2f [expr {$us / 1000.0}] }
puts "ui ms p50 [ms [lindex $times [expr {$k / 2}]]] p99 [ms [lindex $times [expr {$k * 99 / 100}]]] max [ms [lindex $times end]] size [winfo width .]x[winfo height .]"
destroy .
}
close $ch

foreach size $sizes {
    foreach mode $modes {
        set pre {}
        if {[getenv PERF ""] eq "1"} {
            set pre [list perf record -q -e cycles:u -g --user-callchains \
                -o [getenv PERF_DIR .]/perf-$backend-$mode-$size.data --]
        }
        catch {exec {*}$prefix ZTK_FRAME_STATS=1 timeout 600 {*}$pre $ztk $tmp/run.tcl \
            [file join $root bench resize.tcl] $mode $size $frames > $tmp/out 2> $tmp/err}
        set ui {}
        foreach l [split [slurp $tmp/out] \n] {
            if {[string match "ui ms*" $l]} {lappend ui $l}
        }
        if {![llength $ui]} {
            set ui [list "no result: [string range [slurp $tmp/err] end-199 end]"]
        }
        set st ""
        foreach l [split [slurp $tmp/err] \n] {
            if {[regexp {^(events|style|layout|paint|render|frame|draw|frames):} $l]} {
                regsub {count [0-9]+, } $l {} l
                append st [string map {" us" ""} $l] ";"
            }
        }
        puts "$backend $mode-$size: [string trimright [join $ui \n] \n]; $st"
    }
}
cleanup
