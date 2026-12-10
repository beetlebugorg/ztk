# ztk::ios: the command app.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# ztk::ios::app root ?OBJECT?: shows a screen, a navigation stack, or a tab
# screen in place of the Tk window. With no object, the Tk window comes back.

proc ztk::ios::app {sub args} {
    if {$sub ne "root"} {
        return -code error -errorcode [list TCL LOOKUP SUBCOMMAND $sub] "unknown or ambiguous subcommand \"$sub\": must be root"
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
