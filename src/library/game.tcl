# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# `ztk::game view` (src/game/game.zig loads this file at its first call).
# In this stage the view is a toplevel. The fit zooms the whole toplevel
# with `wm attributes -zoom` and puts the game in the middle with the
# padding of the toplevel:
#
# - The game has the logical size of -size, or the requested size of the
#   content of the toplevel.
# - The room is the size of the toplevel at a zoom of 1, less the insets
#   of `tk insets` on each side.
# - letterbox: the largest zoom at which the game fits the room. integer:
#   that zoom down to a whole number, at least 1. fill: the smallest zoom
#   at which the game covers the room. none: a zoom of 1. The zoom stays
#   from 0.5 to 4, in steps of 0.01.
# - A change of the zoom below 0.02 is a rounding of the size, so a fit
#   leaves the zoom as it is, and a resize cannot start a loop of fits.
#
# A fit runs again after each <<Insets>> and each <Configure> of the
# toplevel, as an `after 0` script: a game can change its layout in a
# Configure binding, and the fit then reads the new requested size. The
# fit tells the loop the origin and the size of the game with
# `ztk::priv::gameview`, for the zones of the actions.

namespace eval ::ztk::priv::game {
    # The options of the view of each toplevel: a dict.
    variable views
    array set views {}
    # A fit that waits, by toplevel.
    variable later
    array set later {}
}

proc ::ztk::priv::game::fail {code msg} {
    return -code error -errorcode $code $msg
}

proc ::ztk::priv::game::view {args} {
    variable views
    set usage {wrong # args: should be "ztk::game view ?path? ?-option value ...?"}
    set top .
    if {[llength $args] % 2 == 1} {
        set top [lindex $args 0]
        # An option with no value, and no path of a window.
        if {[string index $top 0] eq "-"} { fail [list TCL WRONGARGS] $usage }
        set args [lrange $args 1 end]
    }
    if {![winfo exists $top]} { fail [list TK LOOKUP WINDOW $top] "bad window path name \"$top\"" }
    if {[winfo toplevel $top] ne $top} { fail [list ZTK GAME VIEW] "\"$top\" is not a toplevel: a view widget comes in a later stage" }
    if {[info exists views($top)]} {
        set o $views($top)
    } else {
        set o {-size {} -fit none -orientation {} -fullscreen 0}
    }
    if {![llength $args]} { return $o }
    foreach {k v} $args {
        switch -exact -- $k {
            -size {
                if {$v ne "" && ([llength $v] != 2 || ![string is integer -strict [lindex $v 0]] || ![string is integer -strict [lindex $v 1]]
                        || [lindex $v 0] < 1 || [lindex $v 1] < 1 || [lindex $v 0] > 16384 || [lindex $v 1] > 16384)} {
                    fail [list ZTK GAME SIZE] "bad size \"$v\": must be a list of a width and a height from 1 to 16384"
                }
            }
            -fit {
                if {$v ni {letterbox fill integer none}} {
                    fail [list ZTK GAME FIT $v] "bad fit \"$v\": must be letterbox, fill, integer, or none"
                }
            }
            -orientation {
                if {$v ni {landscape portrait any}} {
                    fail [list ZTK GAME ORIENTATION $v] "bad orientation \"$v\": must be landscape, portrait, or any"
                }
            }
            -fullscreen {
                if {![string is boolean -strict $v]} {
                    fail [list TCL VALUE NUMBER] "expected boolean value but got \"$v\""
                }
                set v [expr {$v ? 1 : 0}]
            }
            default {
                fail [list TCL LOOKUP OPTION $k] "bad option \"$k\": must be -fit, -fullscreen, -orientation, or -size"
            }
        }
        dict set o $k $v
    }
    set first [expr {![info exists views($top)]}]
    set views($top) $o
    if {[dict exists $args -orientation]} { wm attributes $top -orientation [dict get $o -orientation] }
    if {[dict exists $args -fullscreen]} { wm attributes $top -fullscreen [dict get $o -fullscreen] }
    if {$first} {
        bind $top <<Insets>> [list +::ztk::priv::game::later $top]
        bind $top <Configure> [list +::ztk::priv::game::configured %W $top]
    }
    update idletasks
    fit $top
    return ""
}

proc ::ztk::priv::game::configured {w top} {
    if {$w eq $top} { later $top }
}

proc ::ztk::priv::game::later {top} {
    variable later
    if {[info exists later($top)]} return
    set later($top) 1
    after 0 [list ::ztk::priv::game::fitLater $top]
}

proc ::ztk::priv::game::fitLater {top} {
    variable later
    unset -nocomplain later($top)
    if {[winfo exists $top]} { fit $top }
}

proc ::ztk::priv::game::fit {top} {
    variable views
    if {![info exists views($top)]} return
    set o $views($top)
    set mode [dict get $o -fit]
    set z [wm attributes $top -zoom]
    set i [tk insets $top]
    # The toplevel and the insets at a zoom of 1.
    set w [expr {[winfo width $top] * $z}]
    set h [expr {[winfo height $top] * $z}]
    set sx [expr {max([dict get $i left], [dict get $i right]) * $z}]
    set sy [expr {max([dict get $i top], [dict get $i bottom], [dict get $i keyboard]) * $z}]
    set size [dict get $o -size]
    if {[llength $size] == 2} {
        lassign $size rw rh
    } else {
        set rw [expr {[winfo reqwidth $top] - 2 * [$top cget -padx]}]
        set rh [expr {[winfo reqheight $top] - 2 * [$top cget -pady]}]
    }
    if {$rw <= 1 || $rh <= 1 || $w <= 1 || $h <= 1} return
    set fx [expr {($w - 2 * $sx) / double($rw)}]
    set fy [expr {($h - 2 * $sy) / double($rh)}]
    switch -- $mode {
        letterbox { set nz [expr {min($fx, $fy)}] }
        fill { set nz [expr {max($fx, $fy)}] }
        integer { set nz [expr {max(1.0, floor(min($fx, $fy)))}] }
        default { set nz 1.0 }
    }
    set nz [expr {round(max(0.5, min(4.0, $nz)) * 100) / 100.0}]
    if {abs($nz - $z) >= 0.02} {
        set z $nz
        wm attributes $top -zoom $z
    }
    # The padding puts the game in the middle, and out of the insets.
    set lw [expr {$w / $z}]
    set lh [expr {$h / $z}]
    set px [expr {max(int(($lw - $rw) / 2), int(ceil($sx / $z)), 0)}]
    set py [expr {max(int(($lh - $rh) / 2), int(ceil($sy / $z)), 0)}]
    if {$mode ne "none" && (abs($px - [$top cget -padx]) > 1 || abs($py - [$top cget -pady]) > 1)} {
        $top configure -padx $px -pady $py
    }
    set gw [expr {[llength $size] == 2 ? $rw : 0}]
    set gh [expr {[llength $size] == 2 ? $rh : 0}]
    ::ztk::priv::gameview $top [$top cget -padx] [$top cget -pady] $gw $gh
}
