# SPDX-License-Identifier: BSD-2-Clause
# Writes the spec as JSON for other tools: ember.tokens.json in the format
# of the Design Tokens Community Group ($type, $value, $description), and
# ember.spec.json with the widgets, their state rules, their behavior, and
# the rules of check.tcl with their results.
set dir [file dirname [file normalize [info script]]]
source [file join $dir spec.tcl]
source [file join $dir check.tcl]
namespace eval json {}
proc json::s {v} {
    return "\"[string map {\\ \\\\ \" \\\" \n \\n \t \\t} $v]\""
}
proc json::obj {pairs {ind ""}} {
    set i "$ind  "; set out {}
    foreach {k v} $pairs { lappend out "$i[s $k]: $v" }
    if {![llength $out]} { return "{}" }
    return "\{\n[join $out ",\n"]\n$ind\}"
}
proc json::arr {items {ind ""}} {
    if {![llength $items]} { return {[]} }
    set i "$ind  "
    return "\[\n$i[join $items ",\n$i"]\n$ind\]"
}
proc tok {type value {desc ""}} {
    set p [list {$type} [json::s $type] {$value} [json::s $value]]
    if {$desc ne ""} { lappend p {$description} [json::s $desc] }
    return [json::obj $p "    "]
}
# Tokens.
set color {}
foreach s {light dark} {
    set c {}
    dict for {k v} [dict get $::spec::palette $s] {
        set d [expr {[dict exists $::spec::roles $k] ? [dict get $::spec::roles $k] : ""}]
        lappend c $k [tok color $v $d]
    }
    lappend color $s [json::obj $c "    "]
}
set space {}; dict for {k v} $::spec::space { lappend space $k [tok dimension ${v}px] }
set radius {}; dict for {k v} $::spec::radius { lappend radius $k [tok dimension ${v}px] }
set lines {}; dict for {k v} $::spec::lines { lappend lines $k [tok dimension ${v}px] }
set type {}; dict for {k v} $::spec::type { lappend type $k [json::obj [list {$type} [json::s typography] {$value} [json::obj [list fontSize [json::s [lindex $v 0]px] fontWeight [lindex $v 1]] "      "]] "    "] }
set shade {}; dict for {k v} $::spec::shades { lappend shade $k [tok shadow [lrange $v 0 3] [lindex $v 4]] }
set motion {}; dict for {k v} $::spec::motion { lappend motion $k [tok duration [lindex $v 0] [lindex $v 1]] }
set tokens [json::obj [list color [json::obj $color "  "] space [json::obj $space "  "] radius [json::obj $radius "  "] line [json::obj $lines "  "] type [json::obj $type "  "] shade [json::obj $shade "  "] motion [json::obj $motion "  "]]]
set f [open [file join $dir out ember.tokens.json] w]; puts $f $tokens; close $f
# Spec: widgets and rules.
set ws {}
foreach id $::spec::widgets {
    set w $::spec::w($id)
    set rules {}
    foreach {state part sel props} [dict get $w rules] {
        set pp {}
        dict for {p v} $props { lappend pp $p [json::s [::spec::cssValue $p $v]] }
        lappend rules [json::obj [list state [json::s $state] part [json::s $part] selector [json::s $sel] props [json::obj $pp "        "]] "      "]
    }
    set beh {}; foreach b [dict get $w behavior] { lappend beh [json::s $b] }
    set st {}; foreach s [dict keys [dict get $w states]] { lappend st [json::s $s] }
    lappend ws [json::obj [list id [json::s $id] name [json::s [dict get $w name]] command [json::s [dict get $w cmd]] states [json::arr $st "    "] rules [json::arr $rules "    "] behavior [json::arr $beh "    "]] "  "]
}
set res [check::run]; set rs {}
foreach {id text} $::check::rules {
    set bad {}; foreach b [dict get $res $id] { lappend bad [json::s $b] }
    lappend rs [json::obj [list id [json::s $id] rule [json::s $text] pass [expr {[llength [dict get $res $id]] ? "false" : "true"}] breaks [json::arr $bad "      "]] "  "]
}
set f [open [file join $dir out ember.spec.json] w]
puts $f [json::obj [list name [json::s Ember] tokens [json::s ember.tokens.json] rules [json::arr $rs "  "] widgets [json::arr $ws "  "]]]
close $f
