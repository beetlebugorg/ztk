# ztk::ios: the command app.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# ztk::ios::app root ?OBJECT?: shows a screen, a navigation stack, or a tab
# screen in place of the Tk window. With no object, the Tk window comes back.
# ztk::ios::app configure ?-keepawake ?BOOL??: the options of the app, as
# the configure of a Tk widget. ztk::ios::app cget -keepawake: one option.
# -keepawake 1 keeps the screen on: the idle timer of UIApplication on
# iOS, FLAG_KEEP_SCREEN_ON on Android. The state is in the native views.

proc ztk::ios::app {sub args} {
    switch -- $sub {
        root {}
        cget {
            if {[llength $args] != 1} {
                return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"ztk::ios::app cget option\""
            }
            ztk::ios::_appOption [lindex $args 0]
            return [ztk::ios::_view keepawake]
        }
        configure {
            if {[llength $args] == 0} {
                return [list [list -keepawake keepAwake KeepAwake 0 [ztk::ios::_view keepawake]]]
            }
            if {[llength $args] == 1} {
                ztk::ios::_appOption [lindex $args 0]
                return [list -keepawake keepAwake KeepAwake 0 [ztk::ios::_view keepawake]]
            }
            if {[llength $args] % 2} {
                return -code error -errorcode {TCL WRONGARGS} "value for \"[lindex $args end]\" missing"
            }
            set want {}
            foreach {opt value} $args {
                ztk::ios::_appOption $opt
                if {![string is boolean -strict $value]} {
                    return -code error -errorcode {TCL VALUE NUMBER} "expected boolean value but got \"$value\""
                }
                set want [expr {$value ? 1 : 0}]
            }
            ztk::ios::_view keepawake $want
            return
        }
        default {
            return -code error -errorcode [list TCL LOOKUP SUBCOMMAND $sub] "unknown or ambiguous subcommand \"$sub\": must be cget, configure, or root"
        }
    }
    if {[llength $args] == 0} {
        ztk::ios::_view root
        return
    }
    if {[llength $args] != 1} {
        return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"ztk::ios::app root ?object?\""
    }
    set obj [lindex $args 0]
    if {![ztk::ios::_isScreen $obj] && ![info object isa typeof $obj ztk::ios::NavigationStack] && ![info object isa typeof $obj ztk::ios::TabScreen]} {
        return -code error -errorcode [list ZTK IOS NOTSCREEN $obj] "\"$obj\" is not a screen, a navigation stack, or a tab screen"
    }
    ztk::ios::_view root [$obj _handle]
    return
}

# Checks the name of an option of ztk::ios::app. Tk takes a unique prefix.
proc ztk::ios::_appOption {opt} {
    if {[string length $opt] > 1 && [string first $opt -keepawake] == 0} {
        return -keepawake
    }
    return -code error -errorcode [list TK LOOKUP OPTION $opt] "unknown option \"$opt\""
}
