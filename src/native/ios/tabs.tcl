# ztk::ios: the tab screen.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# A tab screen shows one of its tabs at a time, with a tab bar at the
# bottom of an iPhone and a bar or a sidebar on an iPad. add puts a screen
# or a navigation stack in the next tab, with a title and a symbol of SF
# Symbols. A tap on a tab runs -command with the tab screen appended, and
# cget -selected gives the index of the tab. The tab screen owns its
# tabs, and its destroy frees them.

oo::class create ztk::ios::TabScreen {
    superclass ztk::ios::Object
    variable Tabs
    constructor {args} {
        set Tabs {}
        next tabs {-selected 0 -command {}} {-selected} {*}$args
    }
    destructor {
        foreach t $Tabs { if {[info object isa object $t]} { $t destroy } }
        next
    }
    # add CHILD ?-title TEXT? ?-symbol NAME?: puts CHILD, a screen or a
    # navigation stack, in the next tab. Gives CHILD.
    method add {child args} {
        if {![ztk::ios::_isScreen $child] && ![info object isa typeof $child ztk::ios::NavigationStack]} {
            return -code error -errorcode [list ZTK IOS NOTSCREEN $child] "\"$child\" is not a screen or a navigation stack"
        }
        set opts [dict create -title {} -symbol {}]
        if {[llength $args] % 2} {
            return -code error -errorcode [list TK VALUE_MISSING] "value for \"[lindex $args end]\" missing"
        }
        foreach {opt value} $args {
            if {![dict exists $opts $opt]} {
                return -code error -errorcode [list TK LOOKUP OPTION $opt] "unknown option \"$opt\": must be -symbol or -title"
            }
            dict set opts $opt $value
        }
        ztk::ios::_view tab [my _handle] [$child _handle] [dict get $opts -title] [dict get $opts -symbol]
        lappend Tabs $child
        return $child
    }
    # The screens and navigation stacks of the tabs, in their order.
    method tabs {} { return $Tabs }
    # invoke INDEX: shows the tab INDEX and runs -command, as a tap does.
    method invoke {index} {
        my configure -selected $index
        my _event changed
        return
    }
    # A tap on a tab runs -command.
    method _event {kind} {
        if {$kind eq "changed"} { set kind action }
        next $kind
    }
    export _event
}
