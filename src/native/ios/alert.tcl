# ztk::ios: alerts and action sheets.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# ztk::ios::alert shows an alert of iOS over the window, over the Tk view
# or a native screen, and gives its object at once. A tap on a button
# closes the alert, runs -command with the label of the button appended,
# and destroys the object. The handler of each button is a block of
# src/sys/block.zig, and the tap comes as the question "button INDEX".

oo::class create ztk::ios::Alert {
    variable H Labels Command
    constructor {args} {
        set opts [dict create -title {} -message {} -style alert -buttons {OK} -command {}]
        if {[llength $args] % 2} {
            return -code error -errorcode [list TK VALUE_MISSING] "value for \"[lindex $args end]\" missing"
        }
        foreach {opt value} $args {
            if {![dict exists $opts $opt]} {
                return -code error -errorcode [list TK LOOKUP OPTION $opt] \
                    "unknown option \"$opt\": must be -buttons, -command, -message, -style, or -title"
            }
            dict set opts $opt $value
        }
        if {[llength [dict get $opts -buttons]] == 0} {
            return -code error -errorcode {ZTK IOS NOBUTTON} "an alert needs a button"
        }
        set Command [dict get $opts -command]
        set Labels {}
        set H [ztk::ios::_view new alert [dict get $opts -style] [dict get $opts -title] [dict get $opts -message]]
        set ::ztk::ios::objects($H) [self]
        try {
            foreach button [dict get $opts -buttons] {
                set style [expr {[llength $button] > 1 ? [lindex $button 1] : "default"}]
                ztk::ios::_view button $H [lindex $button 0] $style
                lappend Labels [lindex $button 0]
            }
        } on error {msg opts} {
            catch {ztk::ios::_view destroy $H}
            unset -nocomplain ::ztk::ios::objects($H) H
            return -options $opts $msg
        }
        ztk::ios::_view present $H
    }
    destructor {
        if {[info exists H]} {
            catch {ztk::ios::_view destroy $H}
            unset -nocomplain ::ztk::ios::objects($H)
        }
    }
    # The labels of the buttons, in their order.
    method buttons {} { return $Labels }
    # invoke INDEX: closes the alert as a tap on the button INDEX does.
    method invoke {index} {
        ztk::ios::_view press $H $index
        return
    }
    method _query {what args} {
        if {$what ne "button"} { return "" }
        set label [lindex $Labels [lindex $args 0]]
        set cmd $Command
        try {
            if {$cmd ne ""} { uplevel #0 [list {*}$cmd $label] }
        } finally {
            my destroy
        }
        return ""
    }
    export _query
}

# ztk::ios::alert ?-option value ...?: shows an alert, gives its object.
proc ztk::ios::alert {args} {
    tailcall ztk::ios::Alert new {*}$args
}
