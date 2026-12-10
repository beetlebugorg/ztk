# Copyright (c) 2026 Jeremy Collins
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

# A color of the palette as a token value: #rrggbb stays; rgba(r,g,b,a)
# becomes #rrggbbaa, the form that design tools read.
proc export::hex {color} {
    if {![regexp {^rgba\((\d+),(\d+),(\d+),([0-9.]+)\)$} $color -> r g b a]} { return $color }
    return [format #%02x%02x%02x%02x $r $g $b [expr {round($a * 255)}]]
}

# The color tokens of one scheme.
proc export::scheme {scheme {ind "    "}} {
    set group {}
    dict for {name color} [dict get $::spec::palette $scheme] {
        set role [expr {[dict exists $::spec::roles $name] ? [dict get $::spec::roles $name] : ""}]
        lappend group $name [token color [hex $color] $role]
    }
    return [json::obj $group $ind]
}

proc export::colors {} {
    set out {}
    foreach scheme {light dark} { lappend out $scheme [scheme $scheme] }
    return [json::obj $out "  "]
}

proc export::type {} {
    set out {}
    dict for {name v} $::spec::type {
        set value [json::obj [list fontFamily [json::s Inter] fontSize [json::s [lindex $v 0]px] fontWeight [lindex $v 1]] "      "]
        lappend out $name [json::obj [list {$type} [json::s typography] {$value} $value] "    "]
    }
    return [json::obj $out "  "]
}

# The shadow tokens. Each one names the color of its kind by reference,
# such as {color.shade-press}, so a mode of color gives the shadow of the
# mode. PREFIX is the path of the color group: "color" when the mode is
# the only color group, "color.light" in ember.tokens.json.
proc export::shades {prefix} {
    set out {}
    dict for {name v} $::spec::shades {
        lassign $v inset x y blur desc
        set ref [expr {$name eq "rest" ? "shade" : "shade-$name"}]
        set value [json::obj [list color [json::s "{$prefix.$ref}"] offsetX [json::s [expr {$x eq "0" ? "0px" : $x}]] \
            offsetY [json::s $y] blur [json::s $blur] spread [json::s 0px] inset [expr {$inset eq "inset" ? "true" : "false"}]] "      "]
        lappend out $name [json::obj [list {$type} [json::s shadow] {$value} $value {$description} [json::s $desc]] "    "]
    }
    return [json::obj $out "  "]
}

# The groups with no mode: everything but color and shade.
proc export::core {} {
    set motion {}
    dict for {name v} $::spec::motion { lappend motion $name [token duration [lindex $v 0] [lindex $v 1]] }
    return [list \
        space [dimensions $::spec::space] \
        radius [dimensions $::spec::radius] \
        line [dimensions $::spec::lines] \
        type [type] \
        motion [json::obj $motion "  "]]
}

# ember.tokens.json: one file, with the color of each scheme in its own
# group (color.light, color.dark); the shadows use the light colors.
proc export::tokens {} {
    return [json::obj [list color [colors] {*}[core] shade [shades color.light]]]
}

# ember.SCHEME.tokens.json: one file for each mode, with the same names in
# each, for a tool that imports one file as one mode of its variables.
proc export::mode {scheme} {
    return [json::obj [list color [scheme $scheme] {*}[core] shade [shades color]]]
}

# ember.sets.tokens.json: the sets and themes of Tokens Studio, which
# Penpot also imports. The set core has the tokens with no mode and the
# shadows; the sets light and dark have the colors; a theme turns on core
# and one scheme.
proc export::sets {} {
    set core [json::obj [list {*}[core] shade [shades color]] "  "]
    set themes {}
    foreach scheme {light dark} {
        set name [string totitle $scheme]
        set on [json::obj [list core [json::s enabled] $scheme [json::s enabled]] "      "]
        lappend themes [json::obj [list id [json::s $scheme] name [json::s $name] selectedTokenSets $on] "    "]
    }
    set meta [json::obj [list tokenSetOrder [json::strings {core light dark} "    "]] "  "]
    return [json::obj [list core $core \
        light [json::obj [list color [scheme light "      "]] "  "] \
        dark [json::obj [list color [scheme dark "      "]] "  "] \
        {$themes} [json::arr $themes "  "] {$metadata} $meta]]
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
export::write ember.light.tokens.json [export::mode light]
export::write ember.dark.tokens.json [export::mode dark]
export::write ember.sets.tokens.json [export::sets]
export::write ember.spec.json [export::spec]
