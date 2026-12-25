# An interface of the host program itself for a WebAssembly app: the import
# module of a WIT file, with no generated code.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# `ztk::wasm::run -interface {WIT PREFIX}` gives the module the functions of
# the text WIT. A call of the function `a-b` runs `{*}PREFIX a-b ARGUMENT ...`
# with Tcl values, and its result goes back to the module. So a program adds a
# function with one line of WIT and one proc. The interface `tk` keeps its
# generated glue.tcl, which is faster: a panel calls it more often.
#
# The parser reads the part of WIT that tk.wit has too: type, enum, and func.
# The core signature is the one of docs/other-languages/window-api.md:
#   string, list<string>, list<u8>    a pointer and a length in bytes
#   list<f64>                         a pointer and a count
#   the same as a result              a pointer and the room there. The function
#                                     gives the full length, and a module with too
#                                     little room calls again
#   the rest                          one i32, or one f64
# A function that fails gives 0, NaN, or nothing. A function with the name
# `last-error` gives the text of the last error with no call of PREFIX.

namespace eval ztk::wasm::wit {
    variable enums {}      ;# MODULE.ENUM -> its cases
    variable error         ;# MODULE -> the text of the last error
    array set error {}
    # How an argument with a pointer comes out of the memory of the module.
    variable from {string ztk::wasm::str words ztk::wasm::words bytes ztk::wasm::bytes f64s ztk::wasm::f64s}
    # How a result with a pointer goes into it.
    variable to {string ztk::wasm::put_str words ztk::wasm::put_words bytes ztk::wasm::put_bytes f64s ztk::wasm::put_f64s}
}

# Reads WIT: gives {MODULE ENUMS FUNCS}. FUNCS is a list of {NAME PARAMS RESULT},
# and PARAMS is a list of {NAME KIND}. A kind is s32, f64, bool, string, words,
# bytes, f64s, or {enum NAME}.
proc ztk::wasm::wit::Read {text} {
    regsub -all -line {//.*$} $text "" text
    if {![regexp {interface\s+([\w-]+)\s*\{} $text -> module]} { return -code error "the WIT text has no interface" }
    set kinds {s32 s32 u32 s32 f64 f64 bool bool string string list<string> words list<u8> bytes list<f64> f64s}
    foreach {- name type} [regexp -all -inline {type\s+([\w-]+)\s*=\s*([\w<>-]+)\s*;} $text] {
        dict set kinds $name [Kind $kinds $type]
    }
    set enums {}
    foreach {- name cases} [regexp -all -inline {enum\s+([\w-]+)\s*\{([^\}]*)\}} $text] {
        set list {}
        foreach c [split $cases ,] {
            set c [string trim $c]
            if {$c ne ""} { lappend list $c }
        }
        dict set enums $name $list
        dict set kinds $name [list enum $name]
    }
    set funcs {}
    foreach {- name params - result} [regexp -all -inline {([\w-]+)\s*:\s*func\s*\(([^)]*)\)\s*(->\s*([\w<>-]+))?\s*;} $text] {
        set list {}
        foreach p [split $params ,] {
            if {[string trim $p] eq ""} continue
            if {![regexp {^\s*([\w-]+)\s*:\s*([\w<>-]+)\s*$} $p -> pname type]} {
                return -code error "bad parameter \"[string trim $p]\" of $name"
            }
            lappend list [list [string map {- _} $pname] [Kind $kinds $type]]
        }
        if {$result ne ""} { set result [Kind $kinds $result] }
        lappend funcs [list $name $list $result]
    }
    if {[llength $funcs] != [regexp -all {:\s*func\M} $text]} {
        return -code error "a function of the interface $module has a form that ztk does not read"
    }
    return [list $module $enums $funcs]
}

proc ztk::wasm::wit::Kind {kinds type} {
    if {![dict exists $kinds $type]} { return -code error "ztk has no type \"$type\" for an interface" }
    return [dict get $kinds $type]
}

# Defines the imports of WIT over PREFIX. Gives {MODULE {IMPORT PROC ...}}.
proc ztk::wasm::wit::define {text prefix} {
    variable enums; variable error; variable from; variable to
    lassign [Read $text] module cases funcs
    dict for {name list} $cases { dict set enums $module.$name $list }
    set error($module) ""
    set ns ::ztk::wasm::wit::$module
    namespace eval $ns {}
    set imports {}
    foreach f $funcs {
        lassign $f name params result
        # The core arguments, and the kind of each one that the call reads.
        set args {}; set reads {}
        foreach p $params {
            lassign $p v kind
            switch -- [lindex $kind 0] {
                string - words - bytes { lappend args ${v}_ptr ${v}_len }
                f64s { lappend args ${v}_ptr ${v}_count }
                default { lappend args $v }
            }
            lappend reads $kind
        }
        if {[dict exists $to [lindex $result 0]]} { lappend args out_ptr out_cap }
        set import [string map {- _} $name]
        proc ${ns}::$import $args [format {
            return [ztk::wasm::wit::Run %s [lmap v [info args [lindex [info level 0] 0]] { set $v }]]
        } [list [list $module $name $reads $result $prefix]]]
        lappend imports $import ${ns}::$import
    }
    return [list $module $imports]
}

# Runs one import: reads its arguments, calls the prefix, and writes the result.
proc ztk::wasm::wit::Run {what core} {
    variable error; variable from; variable to
    lassign $what module name reads result prefix
    incr ::ztk::wasm::calls
    set kind [lindex $result 0]
    if {[catch {
        if {$name eq "last-error"} {
            set r $error($module)
        } else {
            set words {}; set i 0
            foreach k $reads {
                set v [lindex $core $i]
                if {[dict exists $from [lindex $k 0]]} {
                    set v [[dict get $from $k] $v [lindex $core [incr i]]]
                } elseif {[lindex $k 0] eq "enum"} {
                    set v [Case $module [lindex $k 1] $v]
                }
                incr i
                lappend words $v
            }
            set r [{*}$prefix $name {*}$words]
        }
        if {[dict exists $to $kind]} {
            set r [[dict get $to $kind] $r {*}[lrange $core end-1 end]]
        } elseif {$kind eq "bool"} {
            set r [expr {$r ? 1 : 0}]
        } elseif {$kind eq "enum"} {
            set r [Number $module [lindex $result 1] $r]
        } elseif {$kind eq ""} {
            set r ""
        }
    } why]} {
        set error($module) $why
        # A text of the module can be a part of the reason.
        puts stderr "$module.$name: [ztk::wasm::tk::visible $why]"
        if {$kind eq ""} return
        # Not in `expr`, which has no NaN.
        if {$kind eq "f64"} { return NaN }
        return 0
    }
    return $r
}

# The case I of an enum, and the number of a case.
proc ztk::wasm::wit::Case {module name i} {
    variable enums
    set cases [dict get $enums $module.$name]
    if {$i < 0 || $i >= [llength $cases]} { return -code error "$name has no case $i" }
    return [lindex $cases $i]
}
proc ztk::wasm::wit::Number {module name case} {
    variable enums
    set i [lsearch -exact [dict get $enums $module.$name] $case]
    if {$i < 0} { return -code error "$name has no case \"$case\"" }
    return $i
}
