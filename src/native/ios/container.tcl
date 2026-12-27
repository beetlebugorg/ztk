# ztk::ios: a container of views, and the stack.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Container is a mixin: add makes a view, puts it in the stack view of
# its object, and keeps it, and destroy frees each view that add made.
# A screen and a stack use it.

oo::class create ztk::ios::Container {
    variable Children
    # add KIND ?-option value ...?: KIND is a key of the classes below.
    # Gives the new object.
    method add {kind args} {
        set classes {label Label image Image button Button switch Switch segmented Segmented picker Picker slider Slider datepicker DatePicker textfield TextField textview TextView stack Stack}
        # A kind with no class on this platform (slider on Android) is
        # no kind. `info commands` looks only in the current namespace for a
        # name with no leading ::, and that is the one of the object.
        dict for {k cls} $classes {
            if {![llength [info commands ::ztk::ios::$cls]]} { dict unset classes $k }
        }
        if {![dict exists $classes $kind]} {
            set names [lsort [dict keys $classes]]
            return -code error -errorcode [list TK LOOKUP KIND $kind] \
                "bad kind \"$kind\": must be [join [lrange $names 0 end-1] {, }], or [lindex $names end]"
        }
        set obj [ztk::ios::[dict get $classes $kind] new {*}$args]
        if {[catch {ztk::ios::_view add [my _handle] [$obj _handle]} msg opts]} {
            $obj destroy
            return -options $opts $msg
        }
        lappend Children $obj
        return $obj
    }
    # The views of add, in their order.
    method views {} {
        if {![info exists Children]} { return {} }
        set live {}
        foreach c $Children { if {[info object isa object $c]} { lappend live $c } }
        return [set Children $live]
    }
    method _freeViews {} {
        foreach c [my views] { $c destroy }
        set Children {}
    }
}

oo::class create ztk::ios::Stack {
    superclass ztk::ios::Object
    mixin ztk::ios::Container
    constructor {args} {
        next stack [dict merge $::ztk::ios::viewOptions {-axis vertical -spacing 8 -alignment fill}] {} {*}$args
    }
    destructor {
        my _freeViews
        next
    }
}
