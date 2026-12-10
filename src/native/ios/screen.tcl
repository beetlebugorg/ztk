# ztk::ios: the screen, and what each screen has on a navigation stack.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Navigable is a mixin of each screen (Screen and ListScreen): its
# navigation stack, push and pop, and the end of the screen. When the
# screen leaves its stack (the back button, a swipe from the edge, or a
# pop), the backend gives the event closed: the method closed runs, the
# stack forgets the screen, and the screen is destroyed. Each class of a
# screen has the empty method closed: a method of a mixin comes before
# the methods of a subclass, so the mixin has none.
#
# A screen is a controller with a column of views along the margins of
# the safe area. The column scrolls when it is longer than the screen. A
# script makes one with new, or subclasses it.

oo::class create ztk::ios::Navigable {
    variable Nav
    # The navigation stack of the screen, or an empty string.
    method navigationStack {} {
        if {![info exists Nav]} { return "" }
        return $Nav
    }
    method _setNav {nav} { set Nav $nav }
    # push SCREEN: shows another screen on the navigation stack of this one.
    method push {screen} {
        [my _nav] push $screen
    }
    # pop: goes back to the screen under this one.
    method pop {} {
        [my _nav] pop
    }
    method _nav {} {
        if {[my navigationStack] eq ""} {
            return -code error -errorcode {ZTK IOS NONAV} "the screen is not on a navigation stack"
        }
        return $Nav
    }
    method _event {kind} {
        if {$kind ne "closed"} { return [next $kind] }
        try {
            my closed
        } finally {
            if {[my navigationStack] ne "" && [info object isa object $Nav]} { $Nav _forget [self] }
            my destroy
        }
    }
    export _setNav _event
}

# Gives 1 when OBJECT is a screen of ztk::ios: a Screen, a ListScreen, or
# a TkScreen.
proc ztk::ios::_isScreen {object} {
    expr {[info object isa typeof $object ztk::ios::Screen] || [info object isa typeof $object ztk::ios::ListScreen]
        || [info object isa typeof $object ztk::ios::TkScreen]}
}

oo::class create ztk::ios::Screen {
    superclass ztk::ios::Object
    mixin ztk::ios::Container ztk::ios::Navigable
    constructor {args} {
        next screen {-title {}} {-title} {*}$args
    }
    destructor {
        my _freeViews
        next
    }
    # Runs when the screen leaves its navigation stack, before destroy.
    # A subclass overrides it, for example to save what the user typed.
    method closed {} {}
}
