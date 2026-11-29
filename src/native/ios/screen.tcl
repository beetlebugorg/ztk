# ztk::ios: the screen.
# SPDX-License-Identifier: BSD-2-Clause
#
# A screen is a controller with a column of views along the margins of
# the safe area. A script makes one with new, or subclasses it.

oo::class create ztk::ios::Screen {
    superclass ztk::ios::Object
    mixin ztk::ios::Container
    variable Nav
    constructor {args} {
        set Nav ""
        next screen {-title {}} {-title} {*}$args
    }
    destructor {
        my _freeViews
        next
    }
    # The navigation stack of the screen, or an empty string.
    method navigationStack {} { return $Nav }
    method _setNav {nav} { set Nav $nav }
    # push SCREEN: shows another screen on the navigation stack of this one.
    method push {screen} {
        if {$Nav eq ""} {
            return -code error -errorcode {ZTK IOS NONAV} "the screen is not on a navigation stack"
        }
        $Nav push $screen
    }
    # pop: goes back to the screen under this one.
    method pop {} {
        if {$Nav eq ""} {
            return -code error -errorcode {ZTK IOS NONAV} "the screen is not on a navigation stack"
        }
        $Nav pop
    }
    export _setNav
}
