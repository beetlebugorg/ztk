# The protocol of the Workshop with the model: the system prompt, and the
# parse of an answer. An answer has one ```json block with the manifest
# and one ```tcl block with main.tcl. A bad answer gives an error with
# the code {WORKSHOP ANSWER ...}, whose text goes back to the model.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

package require json

namespace eval ::workshop::proto {
    # The services that the Workshop can grant. A manifest that asks for
    # another one is a bad answer.
    variable known {display timer store pick ask net input audio.out audio.in bt}
}

# The system prompt: the page of the services and the rules of the
# answer.
proc ::workshop::proto::system {services_md} {
    return "$services_md

## The form of your answer

Answer with exactly two fenced blocks and no other code:

1. A block ```json with the manifest of the program.
2. A block ```tcl with the whole script main.tcl.

When the user sends an error with its stack, answer with a new version
of both blocks that fixes it. Keep the name of the program."
}

# The text of each fenced block with the language LANG.
proc ::workshop::proto::blocks {text lang} {
    set out {}
    # The first quantifier sets the greed of the whole expression in
    # Tcl, so each one is lazy.
    set re "```[string map {. \\.} $lang]\[ \\t\]*?\\n(.*?)\\n```"
    foreach {- body} [regexp -all -inline -- $re $text] { lappend out $body }
    return $out
}

proc ::workshop::proto::Bad {what msg} {
    return -code error -errorcode [list WORKSHOP ANSWER $what] $msg
}

# Parses an answer of the model: a dict with the keys manifest (a dict)
# and main (the script).
proc ::workshop::proto::parse {text} {
    variable known
    set js [blocks $text json]
    set tc [blocks $text tcl]
    if {[llength $js] != 1} { Bad JSON "the answer needs exactly one ```json block with the manifest; it has [llength $js]" }
    if {[llength $tc] != 1} { Bad TCL "the answer needs exactly one ```tcl block with main.tcl; it has [llength $tc]" }
    if {[catch {json::json2dict [lindex $js 0]} m]} { Bad JSON "the manifest is not valid JSON: $m" }
    if {[catch {dict size $m}]} { Bad JSON "the manifest must be a JSON object" }
    foreach k {name services} {
        if {![dict exists $m $k]} { Bad MANIFEST "the manifest has no \"$k\"" }
    }
    set name [dict get $m name]
    if {![regexp {^[a-z0-9][a-z0-9-]{0,63}$} $name]} { Bad MANIFEST "the name \"$name\" must be lower-case letters, digits, and dashes" }
    if {[catch {dict size [dict get $m services]}]} { Bad MANIFEST "\"services\" must be a JSON object" }
    foreach s [dict keys [dict get $m services]] {
        if {$s ni $known} { Bad SERVICE "the service \"$s\" does not exist: use only $known" }
    }
    set main [lindex $tc 0]
    if {![info complete $main]} { Bad TCL "main.tcl is not a complete script: a brace or a quote is not closed" }
    return [dict create manifest $m json [lindex $js 0] main $main]
}

# The message to the model after an error of a version: the error, the
# code, and the stack.
proc ::workshop::proto::errorMessage {msg code stack} {
    return "The program failed with this error. Send a new version that fixes it.\n\nError: $msg\nerrorCode: $code\n\nStack:\n$stack"
}
