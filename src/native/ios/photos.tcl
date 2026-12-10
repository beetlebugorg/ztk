# ztk::ios: the photo picker of iOS.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# ztk::ios::photos shows the photo picker over the window and gives its
# object at once. The picker needs no permission to the photo library.
# When the user picks or cancels, the picker closes, -command runs with
# the list of the paths of the picked files appended (empty for Cancel),
# and the object is destroyed. The files are copies in the temporary
# folder of the app (src/platform/ios/views/photos.zig).

oo::class create ztk::ios::PhotoPicker {
    variable H Command
    constructor {args} {
        set opts [dict create -limit 1 -filter images -format png -command {}]
        if {[llength $args] % 2} {
            return -code error -errorcode [list TK VALUE_MISSING] "value for \"[lindex $args end]\" missing"
        }
        foreach {opt value} $args {
            if {![dict exists $opts $opt]} {
                return -code error -errorcode [list TK LOOKUP OPTION $opt] \
                    "unknown option \"$opt\": must be -command, -filter, -format, or -limit"
            }
            dict set opts $opt $value
        }
        set limit [dict get $opts -limit]
        if {![string is integer -strict $limit] || $limit < 0} {
            return -code error -errorcode {TCL VALUE NUMBER} "expected a count but got \"$limit\""
        }
        set Command [dict get $opts -command]
        set H [ztk::ios::_view new photos $limit [dict get $opts -filter] [dict get $opts -format]]
        set ::ztk::ios::objects($H) [self]
        ztk::ios::_view present $H
    }
    destructor {
        if {[info exists H]} {
            catch {ztk::ios::_view destroy $H}
            unset -nocomplain ::ztk::ios::objects($H)
        }
    }
    # invoke ?PATH ...?: closes the picker as a pick of the files PATH
    # does; with no path, as Cancel does.
    method invoke {args} {
        ztk::ios::_view pick $H {*}$args
        return
    }
    method _query {what args} {
        if {$what ne "picked"} { return "" }
        set cmd $Command
        try {
            if {$cmd ne ""} { uplevel #0 [list {*}$cmd $args] }
        } finally {
            my destroy
        }
        return ""
    }
    export _query
}

# ztk::ios::photos ?-option value ...?: shows the photo picker, gives its
# object.
proc ztk::ios::photos {args} {
    tailcall ztk::ios::PhotoPicker new {*}$args
}
