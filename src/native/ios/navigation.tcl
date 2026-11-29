# ztk::ios: the navigation stack.
# SPDX-License-Identifier: BSD-2-Clause
#
# A navigation stack has a navigation bar with the title of the top
# screen and a back button: new ROOT ?-largeTitles BOOLEAN?. It owns its
# screens, and its destroy frees them.

oo::class create ztk::ios::NavigationStack {
    superclass ztk::ios::Object
    variable Root Screens
    constructor {root args} {
        if {![info object isa typeof $root ztk::ios::Screen]} {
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
        if {![info object isa typeof $screen ztk::ios::Screen]} {
            return -code error -errorcode [list ZTK IOS NOTSCREEN $screen] "\"$screen\" is not a screen"
        }
        ztk::ios::_view push [my _handle] [$screen _handle]
        $screen _setNav [self]
        if {$screen ni $Screens} { lappend Screens $screen }
        return
    }
    # pop: goes back one screen. The screen stays until a script destroys it.
    method pop {} {
        ztk::ios::_view pop [my _handle]
        return
    }
    # The screens of push, in their order. The root screen is the first.
    method screens {} { return $Screens }
}
