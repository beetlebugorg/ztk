# ztk::ios: the navigation stack.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# A navigation stack has a navigation bar with the title of the top
# screen and a back button: new ROOT ?-largeTitles BOOLEAN?. It owns its
# screens, and its destroy frees them. A screen that leaves the stack is
# destroyed after its method closed (screen.tcl).

oo::class create ztk::ios::NavigationStack {
    superclass ztk::ios::Object
    variable Root Screens
    constructor {root args} {
        if {![ztk::ios::_isScreen $root]} {
            return -code error -errorcode [list ZTK IOS NOTSCREEN $root] "\"$root\" is not a screen"
        }
        set Root $root
        set Screens [list $root]
        next navigation {-largeTitles 1} {} {*}$args
        $root _setNav [self]
    }
    method _newArgs {} { return [list [$Root _handle]] }
    destructor {
        foreach s $Screens { if {[info object isa object $s]} { $s destroy } }
        next
    }
    # push SCREEN: shows SCREEN with the animation of the system.
    method push {screen} {
        if {![ztk::ios::_isScreen $screen]} {
            return -code error -errorcode [list ZTK IOS NOTSCREEN $screen] "\"$screen\" is not a screen"
        }
        ztk::ios::_view push [my _handle] [$screen _handle]
        $screen _setNav [self]
        if {$screen ni $Screens} { lappend Screens $screen }
        return
    }
    # pop: goes back one screen. The top screen runs its method closed and
    # is destroyed when the animation ends.
    method pop {} {
        ztk::ios::_view pop [my _handle]
        return
    }
    # The screens on the stack, in their order. The root screen is the first.
    method screens {} { return $Screens }
    method _forget {screen} {
        set i [lsearch -exact $Screens $screen]
        if {$i > 0} { set Screens [lreplace $Screens $i $i] }
    }
    export _forget
}
