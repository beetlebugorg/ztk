# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# `ztk::scene`: a canvas for a scene that stays cheap (src/scenecmd.zig
# loads this file at the first call; docs/commands/scene.md).
#
# The backdrop. `backdrop PATH SCRIPT` runs SCRIPT, which draws with the
# commands of the canvas into PATH, as `%W` gives it. Then the scene takes
# one snapshot of the items of the script (`ztk::snapshot`), with the
# other items hidden, puts it in a photo with the density of the screen,
# and deletes the items: a thousand rectangles become one image item at
# the bottom. A change of the size of the canvas runs SCRIPT again, after
# the resize stops for 150 ms. `paint` changes pixels of the photo, for
# a small change such as a lit window, with no new snapshot.
#
# The animations. `animate PATH SCRIPT -fps N -for MS` runs SCRIPT once
# for each frame, at most N times a second, until MS milliseconds pass,
# SCRIPT returns `done`, or `stop` ends it. An animation runs only while
# the canvas is on the screen: it waits while the window is hidden or
# iconic, or the canvas is unmapped (a check two times a second, which
# draws nothing), and goes on when it shows again. So a scene with no
# running animation draws no frame and uses no CPU.
#
# The budget. A run of SCRIPT longer than half of its frame (1000/N/2
# ms) is counted; the first one writes a line to stderr with the scene,
# the script, and the time, once for each animation. `info` gives the
# counts.

namespace eval ::ztk::priv::scene {
    variable seq 0
    # s(PATH,backdrop) script, s(PATH,size) size of the last draw,
    # s(PATH,image) photo, s(PATH,density), s(PATH,bakes) count.
    variable s
    # a(ID) dict: path script fps until next runs slow worst warned paused
    variable a
}

proc ::ztk::priv::scene::fail {msg} {
    return -code error -errorcode {ZTK SCENE} $msg
}

proc ::ztk::priv::scene::cmd {args} {
    set usage "should be \"ztk::scene create|backdrop|paint|animate|stop|info ?arg ...?\""
    if {[llength $args] == 0} { fail "wrong # args: $usage" }
    set args [lassign $args sub]
    switch -- $sub {
        create { tailcall create {*}$args }
        backdrop { tailcall backdrop {*}$args }
        paint { tailcall paint {*}$args }
        animate { tailcall animate {*}$args }
        stop { tailcall stop {*}$args }
        info { tailcall info_ {*}$args }
    }
    fail "bad subcommand \"$sub\": must be create, backdrop, paint, animate, stop, or info"
}

proc ::ztk::priv::scene::check {path} {
    variable s
    if {![info exists s($path,size)]} { fail "\"$path\" is not a scene" }
}

proc ::ztk::priv::scene::create {args} {
    variable s
    if {[llength $args] < 1 || [llength $args] % 2 == 0} {
        fail "wrong # args: should be \"ztk::scene create pathName ?-option value ...?\""
    }
    set args [lassign $args path]
    canvas $path -highlightthickness 0 -borderwidth 0 {*}$args
    set s($path,size) {}
    set s($path,backdrop) {}
    set s($path,image) {}
    set s($path,density) 1
    set s($path,bakes) 0
    set s($path,paints) {}
    bind $path <Configure> [list ::ztk::priv::scene::resized $path]
    bind $path <Destroy> [list ::ztk::priv::scene::gone %W $path]
    return $path
}

proc ::ztk::priv::scene::gone {w path} {
    variable s
    variable a
    if {$w ne $path} return
    foreach id [array names a] {
        if {[dict get $a($id) path] eq $path} { stop $id }
    }
    catch {after cancel $s($path,later)}
    if {$s($path,image) ne ""} { catch {image delete $s($path,image)} }
    array unset s $path,*
}

proc ::ztk::priv::scene::backdrop {args} {
    variable s
    if {[llength $args] != 2} { fail "wrong # args: should be \"ztk::scene backdrop pathName script\"" }
    lassign $args path script
    check $path
    set s($path,backdrop) $script
    bake $path
    return
}

# The size of a scene changed: a new backdrop after the resize stops.
proc ::ztk::priv::scene::resized {path} {
    variable s
    if {![info exists s($path,size)] || $s($path,backdrop) eq ""} return
    if {[list [winfo width $path] [winfo height $path]] eq $s($path,size)} return
    catch {after cancel $s($path,later)}
    set s($path,later) [after 150 [list ::ztk::priv::scene::bake $path]]
}

proc ::ztk::priv::scene::bake {path} {
    variable s
    if {![winfo exists $path]} return
    update idletasks
    set w [winfo width $path]
    set h [winfo height $path]
    if {$w < 2 || $h < 2} {
        # No size yet: the first <Configure> draws it.
        set s($path,size) {}
        return
    }
    set s($path,size) [list $w $h]
    $path delete ztk_backdrop
    # The items of the other layers hide for the snapshot.
    set others {}
    foreach id [$path find all] {
        if {[$path itemcget $id -state] ne "hidden"} {
            lappend others $id [$path itemcget $id -state]
            $path itemconfigure $id -state hidden
        }
    }
    set before [$path find all]
    uplevel #0 [string map [list %W $path] $s($path,backdrop)]
    set new [lmap id [$path find all] {expr {$id in $before ? [continue] : $id}}]
    set png [ztk::snapshot $path]
    foreach id $new { $path delete $id }
    foreach {id state} $others { $path itemconfigure $id -state $state }
    if {$s($path,image) eq ""} {
        set s($path,image) [image create photo ::ztk::priv::scene::img[incr ::ztk::priv::scene::seq]]
    }
    set img $s($path,image)
    $img blank
    $img configure -density 1 -width 0 -height 0
    $img configure -data $png -format png
    # The snapshot has device pixels: the density shows it at the
    # logical size, with each pixel of the screen.
    set d [expr {max(1, min(4, int(round([image width $img] / double($w)))))}]
    $img configure -density $d
    set s($path,density) $d
    $path create image 0 0 -anchor nw -image $img -tags ztk_backdrop
    $path lower ztk_backdrop
    dict for {rect color} $s($path,paints) { put $path $color {*}$rect }
    incr s($path,bakes)
}

proc ::ztk::priv::scene::paint {args} {
    variable s
    if {[llength $args] != 6} { fail "wrong # args: should be \"ztk::scene paint pathName color x0 y0 x1 y1\"" }
    lassign $args path color x0 y0 x1 y1
    check $path
    # The scene keeps the last color of each rectangle, and puts them on
    # each new backdrop: a paint before the first draw, or before a
    # resize, stays.
    dict set s($path,paints) [list $x0 $y0 $x1 $y1] $color
    if {$s($path,image) eq ""} return
    put $path $color $x0 $y0 $x1 $y1
    return
}

proc ::ztk::priv::scene::put {path color x0 y0 x1 y1} {
    variable s
    set img $s($path,image)
    set d $s($path,density)
    set W [image width $img]
    set H [image height $img]
    # The image gives its size in logical pixels; the pixels of the photo
    # are D times more along each side.
    set px [expr {$W * $d}]
    set py [expr {$H * $d}]
    set x0 [expr {max(0, min($px, int(round($x0 * $d))))}]
    set y0 [expr {max(0, min($py, int(round($y0 * $d))))}]
    set x1 [expr {max(0, min($px, int(round($x1 * $d))))}]
    set y1 [expr {max(0, min($py, int(round($y1 * $d))))}]
    if {$x1 <= $x0 || $y1 <= $y0} return
    $img put $color -to $x0 $y0 $x1 $y1
    return
}

proc ::ztk::priv::scene::animate {args} {
    variable a
    variable seq
    if {[llength $args] < 2 || [llength $args] % 2 != 0} {
        fail "wrong # args: should be \"ztk::scene animate pathName script ?-fps n? ?-for ms?\""
    }
    set args [lassign $args path script]
    check $path
    set fps 30
    set for 10000
    foreach {k v} $args {
        switch -- $k {
            -fps {
                if {![string is integer -strict $v] || $v < 1 || $v > 120} { fail "bad -fps \"$v\": must be 1 to 120" }
                set fps $v
            }
            -for {
                if {![string is integer -strict $v] || $v < 0} { fail "bad -for \"$v\": must be 0 or more milliseconds, 0 for no end" }
                set for $v
            }
            default { fail "bad option \"$k\": must be -fps or -for" }
        }
    }
    set id scene[incr seq]
    set until [expr {$for == 0 ? 0 : [ztk::clock get] + $for}]
    set a($id) [dict create path $path script $script fps $fps until $until next "" runs 0 slow 0 worst 0 warned 0 paused 0]
    dict set a($id) next [after 0 [list ::ztk::priv::scene::tick $id]]
    return $id
}

proc ::ztk::priv::scene::shown {path} {
    if {![winfo exists $path] || ![winfo ismapped $path]} { return 0 }
    return [expr {[wm state [winfo toplevel $path]] eq "normal"}]
}

proc ::ztk::priv::scene::tick {id} {
    variable a
    if {![info exists a($id)]} return
    set path [dict get $a($id) path]
    set gap [expr {max(1, 1000 / [dict get $a($id) fps])}]
    set until [dict get $a($id) until]
    if {$until != 0 && [ztk::clock get] >= $until} { stop $id; return }
    if {![shown $path]} {
        # Hidden: no frame. A check two times a second, which draws
        # nothing, goes on when the scene shows again.
        dict set a($id) paused 1
        dict set a($id) next [after 500 [list ::ztk::priv::scene::tick $id]]
        return
    }
    dict set a($id) paused 0
    set t0 [ztk::clock get]
    set code [catch {uplevel #0 [dict get $a($id) script]} res opts]
    set ms [expr {double([ztk::clock get] - $t0)}]
    if {![info exists a($id)]} return
    dict incr a($id) runs
    if {$ms > [dict get $a($id) worst]} { dict set a($id) worst $ms }
    if {$ms > $gap / 2.0} {
        dict incr a($id) slow
        if {![dict get $a($id) warned]} {
            dict set a($id) warned 1
            puts stderr [format "ztk::scene: %s: a frame of {%s} took %.1f ms; the budget at %d fps is %.1f ms" \
                $path [string range [string trim [dict get $a($id) script]] 0 60] $ms [dict get $a($id) fps] [expr {$gap / 2.0}]]
        }
    }
    if {$code == 1} {
        stop $id
        return -options $opts $res
    }
    if {$code == 3 || ($code in {0 2} && $res eq "done")} { stop $id; return }
    dict set a($id) next [after [expr {max(1, $gap - int($ms))}] [list ::ztk::priv::scene::tick $id]]
}

proc ::ztk::priv::scene::stop {args} {
    variable a
    if {[llength $args] != 1} { fail "wrong # args: should be \"ztk::scene stop id\"" }
    set id [lindex $args 0]
    if {![info exists a($id)]} return
    set next [dict get $a($id) next]
    if {$next ne ""} { after cancel $next }
    unset a($id)
    return
}

proc ::ztk::priv::scene::info_ {args} {
    variable s
    variable a
    if {[llength $args] != 1} { fail "wrong # args: should be \"ztk::scene info pathName\"" }
    set path [lindex $args 0]
    check $path
    set anims {}
    foreach id [lsort -dictionary [array names a]] {
        set x $a($id)
        if {[dict get $x path] ne $path} continue
        lappend anims $id [dict create fps [dict get $x fps] runs [dict get $x runs] slow [dict get $x slow] \
            worst [format %.1f [dict get $x worst]] state [expr {[dict get $x paused] ? "waiting" : "running"}]]
    }
    return [dict create items [llength [$path find all]] bakes $s($path,bakes) density $s($path,density) animations $anims]
}
