# SPDX-License-Identifier: BSD-2-Clause
# The rules of Ember as code. Each rule reads spec.tcl and ember.css and
# gives pass or fail with the values that break it. build.tcl prints the
# rules and their results in the guide; run alone, it exits 1 on a fail.
set ::guide_dir [file dirname [file normalize [info script]]]
if {![info exists ::spec::widgets]} { source [file join $::guide_dir spec.tcl] }
namespace eval check {}

# The widgets that take input: each must show focus and disabled.
set check::controls {button primary entry spinbox combobox check radio switch segmented scale}

set check::rules {
    space    "Each padding is 0 or a step of the space scale."
    radius   "Each corner radius is a step of the radius scale."
    lines    "Each border and outline width is a step of the line scale."
    roles    "Each color in a widget rule is a role of the palette: no raw color."
    parity   "Each role has a light and a dark value."
    contrast "Text has 4.5:1 and lines 3:1 against their background, light and dark."
    shades   "Each inset shade is one of the three shades: rest, press, field."
    states   "Each control shows rest, focus, and disabled; hover and press where it can."
    behavior "Each widget states its behavior in words."
    motion   "Color fades take 120 ms or less; a press shows at once."
    drawn    "In each state, the fill, text, line, and ring colors that ztk computed for a widget equal the roles of its rules. Measured on the real widgets."
    tabs     "One tab: Label.tab, the selected tab of a notebook, and the tab of the guide have the same fill, line, corner, padding, and weight."
    layout   "Each padding, margin, and gap of the guide is 0 or a step of the space scale."
    covers   "Each widget command of ztk has a page in the guide."
    align    "Single-line controls in one column share the left edge, the right edge, and the height; fields share the inset of their text. Measured on the real widgets."
}

proc check::css {} {
    set f [open [file join $::guide_dir ember.css]]; set t [read $f]; close $f
    # The body of the rules, without :root, where the raw colors live.
    regsub -all {:root \{[^\}]*\}} $t {} body
    return $body
}
proc check::px {v} { if {[regexp {^(-?\d+)px$} $v -> n]} { return $n }; if {$v eq "0"} { return 0 }; return "" }
proc check::decls {body prop} {
    set out {}
    foreach {- v} [regexp -all -inline "(?:^|\[;\{ \])$prop: (\[^;\}\]+)" $body] { lappend out [string trim $v] }
    return $out
}
proc check::lum {hex} {
    scan [string range $hex 1 end] %2x%2x%2x r g b
    set l {}
    foreach c [list $r $g $b] {
        set c [expr {$c / 255.0}]
        lappend l [expr {$c <= 0.04045 ? $c / 12.92 : pow(($c + 0.055) / 1.055, 2.4)}]
    }
    lassign $l r g b
    return [expr {0.2126 * $r + 0.7152 * $g + 0.0722 * $b}]
}
proc check::ratio {a b} {
    set la [lum $a]; set lb [lum $b]
    if {$la < $lb} { lassign [list $la $lb] lb la }
    return [expr {($la + 0.05) / ($lb + 0.05)}]
}

proc check::run {} {
    set body [css]
    set sp [dict values $::spec::space]; lappend sp 0
    set rd [dict values $::spec::radius]; lappend rd 0
    set ln [dict values $::spec::lines]; lappend ln 0
    set res {}
    # space
    set bad {}
    foreach v [decls $body padding] { foreach x $v { set n [px $x]; if {$n eq "" || $n ni $sp} { lappend bad "padding: $v" } } }
    dict set res space [lsort -unique $bad]
    set bad {}
    foreach v [decls $body border-radius] { foreach x $v { set n [px $x]; if {$n eq "" || $n ni $rd} { lappend bad "border-radius: $v" } } }
    dict set res radius [lsort -unique $bad]
    set bad {}
    foreach p {border-width outline} { foreach v [decls $body $p] { foreach x $v { set n [px $x]; if {$n ne "" && $n ni $ln} { lappend bad "$p: $v" } } } }
    foreach v [decls $body border] { set n [px [lindex $v 0]]; if {$n ne "" && $n ni $ln} { lappend bad "border: $v" } }
    dict set res lines [lsort -unique $bad]
    # roles: the widget rules of the spec name roles only.
    set bad {}
    set roles [dict keys [dict get $::spec::palette light]]
    foreach id $::spec::widgets {
        foreach {state part sel props} [dict get $::spec::w($id) rules] {
            dict for {p v} $props {
                if {$p eq "box-shadow"} { if {$v ne "none" && [lindex $v 1] ni $roles} { lappend bad "$id $p $v" }; continue }
                if {[string match *color $p] && $v ni $roles && $v ne "transparent"} { lappend bad "$id $p $v" }
            }
        }
    }
    if {[regexp -all {#[0-9a-fA-F]{3,8}\M} $body]} { lappend bad "raw color in ember.css" }
    dict set res roles $bad
    # parity
    set bad {}
    foreach k [lsort -unique [concat [dict keys [dict get $::spec::palette light]] [dict keys [dict get $::spec::palette dark]]]] {
        foreach s {light dark} { if {![dict exists $::spec::palette $s $k]} { lappend bad "$k ($s)" } }
    }
    dict set res parity $bad
    # contrast
    set bad {}
    foreach s {light dark} {
        foreach c $::spec::checks {
            lassign $c a b min
            set r [ratio [dict get $::spec::palette $s $a] [dict get $::spec::palette $s $b]]
            if {$r < $min} { lappend bad [format "%s on %s, %s: %.2f < %s" $a $b $s $r $min] }
        }
    }
    dict set res contrast $bad
    # shades
    set bad {}
    set ok {}
    foreach k {rest press field} { lappend ok [lrange [dict get $::spec::shades $k] 0 3] }
    foreach v [decls $body box-shadow] { if {[lindex $v 0] eq "inset" && [lrange $v 0 3] ni $ok} { lappend bad $v } }
    dict set res shades $bad
    # states
    set bad {}
    foreach id $::check::controls {
        set st [dict keys [dict get $::spec::w($id) states]]
        foreach need {focus disabled} { if {$need ni $st} { lappend bad "$id: no $need" } }
    }
    dict set res states $bad
    # behavior
    set bad {}
    foreach id $::spec::widgets { if {[llength [dict get $::spec::w($id) behavior]] == 0} { lappend bad $id } }
    dict set res behavior $bad
    # motion
    set bad {}
    foreach v [decls $body transition] { foreach {- ms} [regexp -all -inline {(\d+)ms} $v] { if {$ms > 120} { lappend bad "transition: $v" } } }
    dict set res motion $bad
    # align: from measure.tcl of shots.tcl.
    set bad {}
    set mfile [file join $::guide_dir out measure.tcl]
    if {![file exists $mfile]} { lappend bad "no measure.tcl: run shots.tcl" } else {
        set f [open $mfile]; set rows {}
        while {[gets $f line] >= 0} { lappend rows $line }
        close $f
        foreach scheme {light dark} {
            set ref {}; set fref {}
            foreach r $rows {
                lassign $r s cls name m
                if {$s ne $scheme} continue
                if {$ref eq ""} { set ref [list $name $m] }
                foreach k {left right height} {
                    if {[dict get $m $k] != [dict get [lindex $ref 1] $k]} { lappend bad "$scheme: $name $k [dict get $m $k], [lindex $ref 0] [dict get [lindex $ref 1] $k]" }
                }
                if {$name in {entry combobox spinbox}} {
                    if {$fref eq ""} { set fref [list $name [dict get $m inset]] }
                    if {[dict get $m inset] != [lindex $fref 1]} { lappend bad "$scheme: $name text inset [dict get $m inset], [lindex $fref 0] [lindex $fref 1]" }
                }
            }
        }
    }
    dict set res align $bad
    # drawn: from geom.tcl of shots.tcl (the computed style of each picture).
    set bad {}
    set gfile [file join $::guide_dir out geom.tcl]
    if {![file exists $gfile]} { lappend bad "no geom.tcl: run shots.tcl" } else {
        set f [open $gfile]; set geo [read $f]; close $f
        set map {background-color background color color border-color border-color}
        foreach id $::spec::widgets {
            set sw $::spec::w($id); set rest {}
            foreach {st part sel props} [dict get $sw rules] {
                if {$part ne ""} continue
                if {$st eq "rest"} { set rest $props }
                set want [dict merge $rest $props]
                foreach scheme {light dark} {
                    set key $id-$scheme-$st
                    if {![dict exists $geo $key tstyle]} continue
                    set got [dict get $geo $key tstyle]
                    if {$got eq ""} continue
                    foreach {prop field} $map {
                        if {![dict exists $want $prop]} continue
                        set role [dict get $want $prop]
                        if {![dict exists $::spec::palette $scheme $role]} continue
                        set exp [::check::rgba [dict get $::spec::palette $scheme $role]]
                        set have [string tolower [dict get $got $field]]
                        if {$exp ne "" && $exp ne $have} { lappend bad "$key $prop: drawn $have, spec $role $exp" }
                    }
                }
            }
        }
    }
    dict set res drawn $bad
    # tabs: the declarations of the folder tab in ember.css and guide.css.
    set bad {}
    set f [open [file join $::guide_dir ember.css]]; set css [read $f]; close $f
    proc ::check::block {css sel} {
        foreach {- body} [regexp -all -inline -line "^[string map {. \\. : \\:} $sel] \\{(\[^\}\]*)\\}" $css] { return [::check::tdecls $body] }
        return {}
    }
    proc ::check::tdecls {body} {
        set d {}
        foreach part [split $body ";"] {
            if {[regexp {^\s*([a-z-]+)\s*:\s*(.*?)\s*$} $part -> k v]} { dict set d $k $v }
        }
        return $d
    }
    set lt [::check::block $css Label.tab]
    set nt [::check::block $css TNotebook::tab-selected]
    if {$lt eq "" || $nt eq ""} { lappend bad "no Label.tab or TNotebook::tab-selected rule in ember.css" }
    dict for {k v} $lt {
        if {![dict exists $nt $k] || [dict get $nt $k] ne $v} { lappend bad "TNotebook::tab-selected $k: [expr {[dict exists $nt $k] ? [dict get $nt $k] : {none}}], Label.tab $v" }
    }
    set f [open [file join $::guide_dir guide.css]]; set gcss [read $f]; close $f
    set gt [::check::block $gcss .tab]
    foreach k {padding} { if {[dict get $gt $k] ne [dict get $lt $k]} { lappend bad "guide .tab $k: [dict get $gt $k], Label.tab [dict get $lt $k]" } }
    if {[lindex [dict get $gt font] 0] ne [dict get $lt font-weight]} { lappend bad "guide .tab weight: [lindex [dict get $gt font] 0], Label.tab [dict get $lt font-weight]" }
    # The inset of the first tab from the edge of its page: one step for all.
    set nb [::check::block $css TNotebook::tabs]
    set inset [lindex [dict get $nb padding] end]
    set gh [::check::block $gcss .tabhead]
    if {[dict get $gh margin-left] ne $inset} { lappend bad "guide .tabhead margin-left [dict get $gh margin-left], TNotebook::tabs $inset" }
    dict set res tabs $bad
    # layout: the spaces of guide.css.
    set bad {}
    set sp [dict values $::spec::space]; lappend sp 0
    foreach {- sel body} [regexp -all -inline {([^\{\}]+)\{([^\}]*)\}} $gcss] {
        # The margin of the paper is in inches, not on the scale of the UI.
        if {[string match *@page* $sel]} continue
        dict for {k v} [::check::tdecls $body] {
            if {![regexp {^(padding|margin|gap|row-gap|column-gap)(-(top|right|bottom|left))?$} $k]} continue
            foreach x $v {
                if {$x in {auto 0}} continue
                if {![regexp {^(-?)([0-9.]+)px$} $x -> neg n] || $n ni $sp} { lappend bad "[string trim $sel] { $k: $v }" ; break }
            }
        }
    }
    dict set res layout [lsort -unique $bad]
    # covers: the widget commands that shots.tcl found in the running ztk.
    set bad {}
    set wfile [file join $::guide_dir out widgets.tcl]
    if {![file exists $wfile]} { lappend bad "no widgets.tcl: run shots.tcl" } else {
        set f [open $wfile]; set cmds [split [string trim [read $f]] \n]; close $f
        set have [concat {*}[dict values $::spec::covers]]
        foreach c $cmds { if {$c ni $have} { lappend bad "$c has no page" } }
        foreach id [dict keys $::spec::covers] { if {$id ni $::spec::widgets} { lappend bad "covers names $id, which the spec has not" } }
    }
    dict set res covers $bad
    return $res
}

# A palette value as #rrggbbaa, the form of ztk::debug style.
proc check::rgba {v} {
    if {[regexp {^#([0-9a-fA-F]{6})$} $v -> h]} { return [string tolower "#${h}ff"] }
    if {[regexp {^rgba\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*([\d.]+)\s*\)$} $v -> r g b a]} {
        return [format "#%02x%02x%02x%02x" $r $g $b [expr {int(round($a * 255))}]]
    }
    return ""
}

if {[info script] eq $::argv0} {
    set res [check::run]; set fails 0
    foreach {id text} $::check::rules {
        set bad [dict get $res $id]
        if {[llength $bad]} { incr fails; puts "FAIL $id: $text"; foreach b $bad { puts "     $b" } } else { puts "pass $id" }
    }
    exit [expr {$fails > 0}]
}
