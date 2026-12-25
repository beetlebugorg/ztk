# The host of a WebAssembly module in a thread, with no window.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# `ztk::wasm::worker` gives host.tcl, wit.tcl, and this file as one script for
# `thread::create`. It has the parts of the host that need no widget, and
# `ztk::wasm::run` with `-start NAME`, the export that starts the module. The
# module gets its interfaces and nothing else: a function of the module `tk` is
# there, so that one module can have a part with a window too. It does nothing and
# gives 0.

proc ztk::wasm::utf8 {way text} {
    if {$way eq "encode"} { return [encoding convertto utf-8 $text] }
    # A program in the dialect of Tcl 8.6 has no profiles.
    if {[package vcompare [info patchlevel] 9.0] < 0} { return [encoding convertfrom utf-8 $text] }
    return [encoding convertfrom -profile replace utf-8 $text]
}

namespace eval ztk::wasm::native {}
proc ztk::wasm::native::Flush {} {}

# The text with each control character but a tab and a new line as \xHH, so that
# a module sends no escape sequence to the terminal.
namespace eval ztk::wasm::tk {}
proc ztk::wasm::tk::visible {text} {
    set safe ""
    foreach ch [split $text {}] {
        scan $ch %c c
        append safe [expr {($c < 0x20 && $c ni {9 10}) || ($c >= 0x7f && $c <= 0x9f) ? [format {\x%02x} $c] : $ch}]
    }
    return $safe
}

# No device: the program gives each function itself.
proc ztk::wasm::device_grant {m} { return {} }

proc ztk::wasm::Window {m} {
    set all {}
    foreach {module name kind type} [ztcl::wasm imports $m] {
        if {$module in {tk native} && $kind eq "func"} { dict set all $module $name [list ::ztk::wasm::NoWindow $module.$name [lindex $type 1]] }
    }
    return $all
}
proc ztk::wasm::NoWindow {name result args} {
    puts stderr "$name: this part of the module has no window"
    return [expr {$result eq "" ? "" : 0}]
}

proc ztk::wasm::run {args} {
    variable compute; variable interfaces; variable first
    set usage {wrong # args: should be "ztk::wasm::run ?-start name? ?-compute units? ?-interface {wit prefix}? -data bytes"}
    if {[llength $args] % 2} { return -code error $usage }
    foreach {option value} $args {
        switch -- $option {
            -start { set first $value }
            -compute { set compute $value }
            -interface { lappend interfaces {*}$value }
            -data { set data $value }
            default { return -code error "bad option \"$option\": must be -compute, -data, -interface, or -start" }
        }
    }
    if {![info exists data]} { return -code error $usage }
    return [boot $data]
}
