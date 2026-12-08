# SPDX-License-Identifier: BSD-2-Clause
# Writes the spec as JSON for other tools: ember.tokens.json in the format
# of the Design Tokens Community Group ($type, $value, $description), and
# ember.spec.json with the widgets, their state rules, their behavior, and
# the rules of check.tcl with their results.
# Run: ztcl --allow file,channels --tclsh export.tcl
set dir [file dirname [file normalize [info script]]]
source [file join $dir spec.tcl]
source [file join $dir check.tcl]

# A small JSON writer: each value is JSON text already, so a caller nests
# objects and arrays. IND is the indent of the closing bracket.
namespace eval json {}

proc json::s {v} {
    return "\"[string map {\\ \\\\ \" \\\" \n \\n \t \\t} $v]\""
}

proc json::obj {pairs {ind ""}} {
    set out {}
    foreach {k v} $pairs { lappend out "$ind  [s $k]: $v" }
    if {![llength $out]} { return "{}" }
    return "\{\n[join $out ",\n"]\n$ind\}"
}

proc json::arr {items {ind ""}} {
    if {![llength $items]} { return {[]} }
    return "\[\n$ind  [join $items ",\n$ind  "]\n$ind\]"
}

# A list of strings as a JSON array.
proc json::strings {items {ind ""}} {
    return [arr [lmap v $items { s $v }] $ind]
}

namespace eval export {}

# One design token: its type, its value, and an optional description.
proc export::token {type value {desc ""}} {
    set pairs [list {$type} [json::s $type] {$value} [json::s $value]]
    if {$desc ne ""} { lappend pairs {$description} [json::s $desc] }
    return [json::obj $pairs "    "]
}

# A group of dimension tokens from a dict of names and px.
proc export::dimensions {sizes} {
    set out {}
    dict for {name px} $sizes { lappend out $name [token dimension ${px}px] }
    return [json::obj $out "  "]
}

proc export::colors {} {
    set out {}
    foreach scheme {light dark} {
        set group {}
        dict for {name color} [dict get $::spec::palette $scheme] {
            set role [expr {[dict exists $::spec::roles $name] ? [dict get $::spec::roles $name] : ""}]
            lappend group $name [token color $color $role]
        }
        lappend out $scheme [json::obj $group "    "]
    }
    return [json::obj $out "  "]
}

proc export::type {} {
    set out {}
    dict for {name v} $::spec::type {
        set value [json::obj [list fontSize [json::s [lindex $v 0]px] fontWeight [lindex $v 1]] "      "]
        lappend out $name [json::obj [list {$type} [json::s typography] {$value} $value] "    "]
    }
    return [json::obj $out "  "]
}

proc export::tokens {} {
    set shade {}
    dict for {name v} $::spec::shades { lappend shade $name [token shadow [lrange $v 0 3] [lindex $v 4]] }
    set motion {}
    dict for {name v} $::spec::motion { lappend motion $name [token duration [lindex $v 0] [lindex $v 1]] }
    return [json::obj [list \
        color [colors] \
        space [dimensions $::spec::space] \
        radius [dimensions $::spec::radius] \
        line [dimensions $::spec::lines] \
        type [type] \
        shade [json::obj $shade "  "] \
        motion [json::obj $motion "  "]]]
}

# One widget page: its states, its rules as CSS, and its behavior.
proc export::widget {id} {
    set w $::spec::w($id)
    set rules {}
    foreach {state part selector props} [dict get $w rules] {
        set decls {}
        dict for {p v} $props { lappend decls $p [json::s [::spec::cssValue $p $v]] }
        lappend rules [json::obj [list state [json::s $state] part [json::s $part] \
            selector [json::s $selector] props [json::obj $decls "        "]] "      "]
    }
    return [json::obj [list id [json::s $id] name [json::s [dict get $w name]] \
        command [json::s [dict get $w cmd]] \
        states [json::strings [dict keys [dict get $w states]] "    "] \
        rules [json::arr $rules "    "] \
        behavior [json::strings [dict get $w behavior] "    "]] "  "]
}

# Each rule of check.tcl with its result.
proc export::rules {} {
    set results [check::run]
    set out {}
    foreach {id text} $::check::rules {
        set breaks [dict get $results $id]
        set pass [expr {[llength $breaks] ? "false" : "true"}]
        lappend out [json::obj [list id [json::s $id] rule [json::s $text] pass $pass \
            breaks [json::strings $breaks "      "]] "  "]
    }
    return $out
}

proc export::spec {} {
    set widgets [lmap id $::spec::widgets { widget $id }]
    return [json::obj [list name [json::s Ember] tokens [json::s ember.tokens.json] \
        rules [json::arr [rules] "  "] widgets [json::arr $widgets "  "]]]
}

proc export::write {name text} {
    set f [open [file join $::dir out $name] w]
    puts $f $text
    close $f
}

export::write ember.tokens.json [export::tokens]
export::write ember.spec.json [export::spec]
