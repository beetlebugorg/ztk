# The host of a WebAssembly app: the module `tk` of tk.wit over the
# commands of Tk, on the engine `ztcl::wasm`.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# `ztk::wasm::run FILE` loads the module, gives it the imports of the
# module `tk`, and calls its export app_init. A command, a binding, or a
# timer of the app calls ztk::wasm::event, which calls the export
# app_event. The command `ztk::wasm::run` is native (src/wasmapp.zig): its
# first call reads this file, glue.tcl, and tk.tcl, and then calls
# ztk::wasm::start.
#
# A module that imports a family of the device APIs (ztcl:device: info,
# location, motion, audio) gets it through ztcl::wasm::host when the app
# has its capability. Its readings call app_event too, through the queue
# of the events (device_event).
#
# The imports have two layers. glue.tcl has one proc for each import: it
# reads the core arguments and writes the result. tools/wasm-tk-gen.py
# writes that file from tk.wit. tk.tcl has the proc ztk::wasm::tk::NAME
# of each function, with Tcl values, over the commands of Tk. The module
# `native` of native.wit has the same two layers: native-glue.tcl and
# native.tcl, over the classes of ztk::ios and ztk::android.
package require ztcl::wasm

namespace eval ztk::wasm {
    variable inst ""       ;# the instance handle
    variable kept ""       ;# the full text of the last string result
    variable depth 0       ;# the count of calls of the module that are in progress
    variable ev {}         ;# the fields of the event: x y rootx rooty button delta key
    variable queue {}      ;# the events that wait for the return of the module
    variable calls 0       ;# the count of calls of the imports
    variable ids {}        ;# the name of set-id -> the path of the widget
    variable item_ids      ;# (path of the canvas, name of item-set-id) -> the item
    array set item_ids {}
    variable compute ""    ;# the compute limit of each call of the module, or none
    variable frames {}     ;# the frame of each app of `run -in` -> its namespace
    variable instances 0   ;# the count of the apps of `run -in`
    variable first app_init ;# the export that starts the module
    variable interfaces {} ;# WIT PREFIX ... of `run -interface` (wit.tcl)
}

# The text of len bytes at ptr.
proc ztk::wasm::str {ptr len} {
    variable inst
    if {$len == 0} { return "" }
    return [ztk::wasm::utf8 decode [ztcl::wasm memory $inst read $ptr $len]]
}

# The list of words at ptr: for each word, its byte length as a 32-bit
# little-endian number, then its UTF-8 bytes.
proc ztk::wasm::words {ptr len} {
    variable inst
    if {$len == 0} { return {} }
    set buf [ztcl::wasm memory $inst read $ptr $len]
    set words {}
    set at 0
    while {$at + 4 <= $len} {
        binary scan $buf @${at}iu n
        incr at 4
        lappend words [ztk::wasm::utf8 decode [string range $buf $at [expr {$at + $n - 1}]]]
        incr at $n
    }
    return $words
}

# The list of count f64 values at ptr.
proc ztk::wasm::f64s {ptr count} {
    variable inst
    if {$count == 0} { return {} }
    binary scan [ztcl::wasm memory $inst read $ptr [expr {$count * 8}]] q* values
    return $values
}

# Writes a string result: at most cap bytes at ptr. Keeps the full text
# for the import `result`. Gives the full byte length.
proc ztk::wasm::put_str {text ptr cap} {
    variable inst; variable kept
    set kept $text
    set bytes [ztk::wasm::utf8 encode $text]
    set n [string length $bytes]
    if {$n > $cap} { set bytes [string range $bytes 0 [expr {$cap - 1}]] }
    if {$bytes ne ""} { ztcl::wasm memory $inst write $ptr $bytes }
    return $n
}

# The bytes of a list<u8>, and the way back. A longer result than cap writes
# nothing: a part of a list of words is no list.
proc ztk::wasm::bytes {ptr len} {
    variable inst
    if {$len == 0} { return "" }
    return [ztcl::wasm memory $inst read $ptr $len]
}
proc ztk::wasm::put_bytes {bytes ptr cap} {
    variable inst
    set n [string length $bytes]
    if {$n > 0 && $n <= $cap} { ztcl::wasm memory $inst write $ptr $bytes }
    return $n
}
proc ztk::wasm::put_words {words ptr cap} {
    set buf ""
    foreach w $words {
        set w [ztk::wasm::utf8 encode $w]
        append buf [binary format i [string length $w]] $w
    }
    return [put_bytes $buf $ptr $cap]
}

# Writes a list result: at most cap f64 values at ptr. Gives the full
# count.
proc ztk::wasm::put_f64s {values ptr cap} {
    variable inst
    set n [llength $values]
    set part [lrange $values 0 [expr {$cap - 1}]]
    if {[llength $part]} { ztcl::wasm memory $inst write $ptr [binary format q* $part] }
    return $n
}

# The Tk name of the case i of an enum.
proc ztk::wasm::enum {name i} {
    variable enums
    return [lindex [dict get $enums $name] $i]
}

# The Tk color of 0xRRGGBBAA. Alpha 0 gives the empty color.
proc ztk::wasm::color {v} {
    set v [expr {$v & 0xffffffff}]
    if {($v & 0xff) == 0} { return "" }
    return [format #%06x [expr {$v >> 8}]]
}

# Writes the error of an import to the standard error.
proc ztk::wasm::fail {name msg} {
    puts stderr "tk.$name: $msg"
}

# Calls an export. The depth count shows that the module is running.
# After the module returns, the events of the queue run.
proc ztk::wasm::Call {name args} {
    variable inst; variable depth; variable queue
    variable compute
    incr depth
    set limit [expr {$compute eq "" ? {} : [list -limit $compute --]}]
    set code [catch {ztcl::wasm call $inst $name {*}$limit {*}$args} r opts]
    incr depth -1
    if {$code} { puts stderr "$name: $r" }
    while {$depth == 0 && [llength $queue]} {
        set queue [lassign $queue next]
        if {[lindex $next 0] eq "-native"} {
            ztk::wasm::native::fire {*}[lrange $next 1 end]
        } elseif {[lindex $next 0] eq "-device"} {
            device_event {*}[lrange $next 1 end]
        } else {
            event {*}$next
        }
    }
    if {$depth == 0} { ztk::wasm::native::Flush }
    return -options $opts $r
}

# The script of each binding and timer of the app. It keeps the fields
# of the event and calls app_event with the callback. An event that
# fires while the module runs (for example in `update`) goes into a
# queue: the module is never entered two times.
proc ztk::wasm::event {cb args} {
    variable depth; variable ev; variable queue
    if {$depth > 0} {
        lappend queue [list $cb {*}$args]
        return
    }
    set ev $args
    Call app_event $cb
    return
}

# A reading of the device APIs (the families of ztcl:device): the
# `deliver` prefix of ztcl::wasm::host. A reading that comes while the
# module runs waits in the queue, with the other events.
proc ztk::wasm::device_event {ctx cb d} {
    variable depth; variable queue
    if {$depth > 0} {
        lappend queue [list -device $ctx $cb $d]
        return
    }
    ::ztcl::wasm::host::device::Deliver $ctx $cb $d [list ztk::wasm::Call app_event]
}

# The families of the device APIs that the module imports and the app
# has: the grant of ztcl::wasm::host. A family needs the capability of
# its command (`ztk bundle --allow`), and a module that imports a family
# that the app lacks fails at the instantiation.
proc ztk::wasm::device_grant {m} {
    set grant {}
    foreach {family cmd} {info ::ztcl::device location ::ztcl::location motion ::ztcl::motion audio ::ztcl::audio} {
        if {[info commands $cmd] eq ""} continue
        foreach {mod name kind type} [ztcl::wasm imports $m] {
            if {$mod eq $family} {
                dict set grant $family {}
                break
            }
        }
    }
    return $grant
}

# The command of a widget. A scale adds its value, which the app reads
# from the widget.
proc ztk::wasm::command {cb args} {
    event $cb
}

# The path of the widget with a name of set-id, for a script that
# drives the app. `-in FRAME` names the app of `run -in FRAME`.
proc ztk::wasm::widget {args} {
    variable ids
    lassign [In $args] frame args
    if {$frame ne ""} { return [[App $frame]::widget {*}$args] }
    if {[llength $args] != 1} {
        return -code error -errorcode {TCL WRONGARGS} {wrong # args: should be "ztk::wasm::widget ?-in frame? id"}
    }
    return [dict get $ids [lindex $args 0]]
}

# The item with a name of item-set-id, on the canvas with a name of set-id.
proc ztk::wasm::item {args} {
    variable item_ids
    lassign [In $args] frame args
    if {$frame ne ""} { return [[App $frame]::item {*}$args] }
    if {[llength $args] != 2} {
        return -code error -errorcode {TCL WRONGARGS} {wrong # args: should be "ztk::wasm::item ?-in frame? canvas id"}
    }
    lassign $args canvas id
    return $item_ids([widget $canvas],$id)
}

# ---- Several apps in one window (ztk#759) ----
#
# `ztk::wasm::run -in FRAME FILE` runs an app with the frame as its root.
# src/wasmapp.zig loads the host scripts again with the namespace
# ztk::wasm::iN in place of ztk::wasm, so each app has its own instance,
# memory, handles, events, and variables.

# The frame of `-in FRAME` at the start or at the end of the words, and
# the other words.
proc ztk::wasm::In {words} {
    if {[lindex $words 0] eq "-in" && [llength $words] >= 2} { return [list [lindex $words 1] [lrange $words 2 end]] }
    if {[lindex $words end-1] eq "-in"} { return [list [lindex $words end] [lrange $words 0 end-2]] }
    return [list "" $words]
}

# The namespace of the app of a frame. The frame "." is the first app.
proc ztk::wasm::App {frame} {
    variable frames
    if {$frame eq "."} { return ::ztk::wasm }
    if {![dict exists $frames $frame]} { return -code error "no WebAssembly app in \"$frame\"" }
    return ::[dict get $frames $frame]
}

# Checks the frame of `run -in` and gives the number of the new app.
proc ztk::wasm::Claim {frame} {
    variable frames; variable instances
    if {![::winfo exists $frame]} { return -code error "bad window path name \"$frame\"" }
    if {[dict exists $frames $frame]} { return -code error "\"$frame\" has a WebAssembly app" }
    return [incr instances]
}

# Gives the app of namespace ns the frame as its root.
proc ztk::wasm::Add {frame ns} {
    variable frames
    set ::${ns}::tk::path(1) $frame
    dict set frames $frame $ns
    # The frame goes away with its app: a new app can use the path again.
    ::bind $frame <Destroy> [list ztk::wasm::Drop $frame %W]
}

proc ztk::wasm::Drop {frame w} {
    variable frames
    if {$w ne $frame || ![dict exists $frames $frame]} return
    set ns [dict get $frames $frame]
    dict unset frames $frame
    foreach {t id} [array get ::${ns}::tk::timers] { ::after cancel $id }
    after idle [list namespace delete ::$ns]
}

proc ztk::wasm::start {file} {
    # The bytes come through a channel, so the file can be in the mount
    # of a bundled app or below a root folder, as each file of a script.
    set ch [open $file r]
    fconfigure $ch -translation binary
    set bytes [read $ch]
    close $ch
    return [boot $bytes]
}

# Runs the module of these bytes: gives it the imports and calls its first export.
proc ztk::wasm::boot {bytes} {
    variable inst; variable interfaces; variable first
    set m [ztcl::wasm new $bytes]
    set all [Window $m]
    foreach {text prefix} $interfaces { lappend all {*}[ztk::wasm::wit::define $text $prefix] }
    set opts [list -imports $all]
    # A module from a WASI toolchain gets the WASI imports. They have no
    # folder, no clock, and no arguments.
    set wasi 0
    foreach {mod name kind type} [ztcl::wasm imports $m] {
        if {$mod eq "wasi_snapshot_preview1"} { set wasi 1 }
    }
    if {$wasi} { lappend opts -wasi {} }
    set grant [device_grant $m]
    if {[dict size $grant]} {
        package require ztcl::wasm::host
        set ::ztcl::wasm::host::device::deliver ztk::wasm::device_event
        set inst [ztcl::wasm::host instantiate $m -grant $grant {*}$opts]
    } else {
        set inst [ztcl::wasm instantiate $m {*}$opts]
    }
    # The engine calls _initialize of a WASI module. A module with no WASI
    # import can also have it, for the setup of its runtime.
    if {!$wasi} {
        foreach {name kind type} [ztcl::wasm exports $m] {
            if {$name eq "_initialize"} { Call _initialize }
        }
    }
    Call $first
}

# The imports with a window. worker.tcl has others in their place.
proc ztk::wasm::Window {m} {
    variable imports; variable native_imports
    return [list tk $imports native $native_imports]
}
