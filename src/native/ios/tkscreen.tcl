# ztk::ios: the Tk window as a screen.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# A Tk screen holds the Tk window of the app, with its widgets, as one
# screen of a navigation stack or one tab of a tab screen. So a Tk app
# gets a native navigation bar, pushes native screens over its window,
# and comes back to it with the back button. The bar of the navigation
# stack is in the insets of the window (tk insets), so a Tk app that
# keeps its widgets in the insets stays clear of it. The app has one Tk
# window, so one Tk screen at a time. destroy of a Tk screen keeps the Tk
# window, and ztk::ios::app root with no object shows it again alone.

oo::class create ztk::ios::TkScreen {
    superclass ztk::ios::Object
    mixin ztk::ios::Navigable
    constructor {args} {
        next tkscreen {-title {}} {-title} {*}$args
    }
    # Runs when the screen leaves its navigation stack, before destroy.
    method closed {} {}
}
