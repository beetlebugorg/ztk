# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The rules of Ember as code. Each rule reads spec.tcl, ember.css,
# guide.css, or the measures of shots.tcl, and gives the list of values
# that break it: an empty list is a pass. build.tcl prints the rules and
# their results in the guide; run alone, check.tcl exits 1 on a fail.
# Run: ztcl --allow file,channels --tclsh check.tcl
set ::guide_dir [file dirname [file normalize [info script]]]
if {![info exists ::spec::widgets]} { source [file join $::guide_dir spec.tcl] }

namespace eval check {
    # The widgets that take input: each must show focus and disabled.
    variable controls {button primary danger entry spinbox combobox check radio switch segmented scale}
    # Each rule: its id (a proc check::rule::ID) and its text.
    variable rules {
        space    "Each padding is 0 or a step of the space scale."
        radius   "Each corner radius is a step of the radius scale."
        lines    "Each border and outline width is a step of the line scale."
        roles    "Each color in a widget rule is a role of the palette: no raw color."
        parity   "Each role has a light and a dark value."
        contrast "Text has 4.5:1 and lines 3:1 against their background, light and dark."
        more     "With more contrast, text has 7:1 and lines, edges, and the focus ring 3:1, light and dark; a press changes the fill, not only the shade."
        shades   "Each inset shade is one of the three shades: rest, press, field."
        states   "Each control shows rest, focus, and disabled; hover and press where it can."
        behavior "Each widget states its behavior in words."
        motion   "Color fades take 120 ms or less; a press shows at once."
        drawn    "In each state, the fill, text, line, and ring colors that ztk computed for a widget equal the roles of its rules. Measured on the real widgets."
        tabs     "One tab: Label.tab, the selected tab of a notebook, and the tab of the guide have the same fill, line, corner, padding, and weight."
        layout   "Each padding, margin, and gap of the guide and of the frames of the docs sites (ember.css) is 0 or a step of the space scale."
        covers   "Each widget command of ztk has a page in the guide."
        site     "On the docs sites, each text color has 4.5:1 against each background it is on, light and dark."
        align    "Single-line controls in one column share the left edge, the right edge, and the height; fields share the inset of their text. Measured on the real widgets."
        written  "src/themes/ember.css and docs/site/ember.css are the output of theme.tcl from spec.tcl, byte for byte: no hand edit."
    }
    namespace eval rule {}
}

# --- Reading the inputs ---------------------------------------------------

proc check::readFile {name} {
    set f [open [file join $::guide_dir $name]]
    set data [read $f]
    close $f
    return $data
}

# The body of the rules of ember.css, without :root, where the raw colors live.
proc check::css {} {
    regsub -all {:root \{[^\}]*\}} [readFile ../../src/themes/ember.css] {} body
    return $body
}

# The lines of a file of shots.tcl in out/, or an error text to report.
proc check::measured {name} {
    if {![file exists [file join $::guide_dir out $name]]} { return -code error "no $name: run shots.tcl" }
    return [readFile [file join out $name]]
}

# Each value of a property in a CSS text, in order.
proc check::decls {body prop} {
    set out {}
    foreach {- v} [regexp -all -inline "(?:^|\[;\{ \])$prop: (\[^;\}\]+)" $body] { lappend out [string trim $v] }
    return $out
}

# The declarations of the first rule with the selector SEL, as a dict.
proc check::block {css sel} {
    set re "^[string map {. \\. : \\:} $sel] \\{(\[^\}\]*)\\}"
    foreach {- body} [regexp -all -inline -line $re $css] { return [tdecls $body] }
    return {}
}

# The declarations of one rule body, as a dict of property and value.
proc check::tdecls {body} {
    set d {}
    foreach part [split $body ";"] {
        if {[regexp {^\s*([a-z-]+)\s*:\s*(.*?)\s*$} $part -> k v]} { dict set d $k $v }
    }
    return $d
}

# --- Values ----------------------------------------------------------------

# The number of a length in px, 0 for "0", or "" for another unit.
proc check::px {v} {
    if {[regexp {^(-?\d+)px$} $v -> n]} { return $n }
    if {$v eq "0"} { return 0 }
    return ""
}

# The steps of a scale of the spec, with 0.
proc check::scale {name} {
    set steps [dict values [set ::spec::$name]]
    lappend steps 0
    return $steps
}

# The relative luminance of a color #rrggbb (WCAG 2).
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

# The contrast ratio of two colors.
proc check::ratio {a b} {
    set la [lum $a]
    set lb [lum $b]
    if {$la < $lb} { lassign [list $la $lb] lb la }
    return [expr {($la + 0.05) / ($lb + 0.05)}]
}

# A palette value as #rrggbbaa, the form of ztk::debug style.
proc check::rgba {v} {
    if {[regexp {^#([0-9a-fA-F]{6})$} $v -> h]} { return [string tolower "#${h}ff"] }
    if {[regexp {^rgba\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*([\d.]+)\s*\)$} $v -> r g b a]} {
        return [format "#%02x%02x%02x%02x" $r $g $b [expr {int(round($a * 255))}]]
    }
    return ""
}

# Each length of the values of PROP that is not a step of SCALE.
proc check::offScale {body prop scale} {
    set bad {}
    foreach v [decls $body $prop] {
        foreach x $v {
            set n [px $x]
            if {$n eq "" || $n ni [scale $scale]} { lappend bad "$prop: $v" }
        }
    }
    return $bad
}

# --- The rules ---------------------------------------------------------------

proc check::rule::space {body} {
    return [lsort -unique [::check::offScale $body padding space]]
}

proc check::rule::radius {body} {
    return [lsort -unique [::check::offScale $body border-radius radius]]
}

# A width in another unit than px (such as "solid") is no width.
proc check::rule::lines {body} {
    set lines [::check::scale lines]
    set bad {}
    foreach p {border-width outline} {
        foreach v [::check::decls $body $p] {
            foreach x $v {
                set n [::check::px $x]
                if {$n ne "" && $n ni $lines} { lappend bad "$p: $v" }
            }
        }
    }
    foreach v [::check::decls $body border] {
        set n [::check::px [lindex $v 0]]
        if {$n ne "" && $n ni $lines} { lappend bad "border: $v" }
    }
    return [lsort -unique $bad]
}

# The widget rules of the spec name roles only, and ember.css has no raw color.
proc check::rule::roles {body} {
    set roles [dict keys [dict get $::spec::palette light]]
    set bad {}
    foreach id $::spec::widgets {
        foreach {state part sel props} [dict get $::spec::w($id) rules] {
            dict for {p v} $props {
                if {$p eq "box-shadow"} {
                    if {$v ne "none" && [lindex $v 1] ni $roles} { lappend bad "$id $p $v" }
                } elseif {[string match *color $p] && $v ni $roles && $v ne "transparent"} {
                    lappend bad "$id $p $v"
                }
            }
        }
    }
    if {[regexp -all {#[0-9a-fA-F]{3,8}\M} $body]} { lappend bad "raw color in ember.css" }
    return $bad
}

proc check::rule::parity {body} {
    set names [concat [dict keys [dict get $::spec::palette light]] [dict keys [dict get $::spec::palette dark]]]
    set bad {}
    foreach k [lsort -unique $names] {
        foreach s {light dark} {
            if {![dict exists $::spec::palette $s $k]} { lappend bad "$k ($s)" }
        }
    }
    return $bad
}

proc check::rule::contrast {body} {
    set bad {}
    foreach s {light dark} {
        foreach c $::spec::checks {
            lassign $c a b min
            set r [::check::ratio [dict get $::spec::palette $s $a] [dict get $::spec::palette $s $b]]
            if {$r < $min} { lappend bad [format "%s on %s, %s: %.2f < %s" $a $b $s $r $min] }
        }
    }
    return $bad
}

proc check::rule::more {body} {
    set bad {}
    foreach s {light dark} {
        set pal [dict merge [dict get $::spec::palette $s] [dict get $::spec::more $s]]
        foreach c $::spec::checks_more {
            lassign $c a b min
            set r [::check::ratio [dict get $pal $a] [dict get $pal $b]]
            if {$r < $min} { lappend bad [format "more: %s on %s, %s: %.2f < %s" $a $b $s $r $min] }
        }
    }
    if {![regexp {prefers-contrast: more\) \{[^@]*Button:active[^\}]*background-color: var\(--fg\)} [::check::readFile ../../src/themes/ember.css]]} {
        lappend bad "more: no press fill in ember.css"
    }
    return $bad
}

# The color of a variable of the sites: a role gives the palette color.
proc check::siteColor {scheme var} {
    set v [dict get $::spec::site $scheme $var]
    set pal [dict get $::spec::palette $scheme]
    if {[dict exists $pal $v]} { return [dict get $pal $v] }
    return $v
}

proc check::rule::site {body} {
    set bad {}
    set pairs {
        {text bg} {text surface} {text bg-soft} {text code-bg} {text-2 bg} {text-2 surface}
        {text-3 bg} {text-3 surface} {text-3 code-bg} {text-3 bg-deep} {sib bg}
        {accent bg} {accent surface} {accent-ink accent} {safe-ink safe} {safe-ink safe-strong}
        {ink-bar-text ink-bar} {warn bg} {warn warn-soft}
        {tok-kw code-bg} {tok-str code-bg} {tok-var code-bg} {tok-com code-bg} {tok-num code-bg}
    }
    foreach s {light dark} {
        foreach p $pairs {
            lassign $p a b
            set r [::check::ratio [::check::siteColor $s $a] [::check::siteColor $s $b]]
            if {$r < 4.5} { lappend bad [format "site --%s on --%s, %s: %.2f < 4.5" $a $b $s $r] }
        }
    }
    return $bad
}

proc check::rule::shades {body} {
    set ok [lmap k {rest press field} { lrange [dict get $::spec::shades $k] 0 3 }]
    set bad {}
    foreach v [::check::decls $body box-shadow] {
        if {[lindex $v 0] eq "inset" && [lrange $v 0 3] ni $ok} { lappend bad $v }
    }
    return $bad
}

proc check::rule::states {body} {
    set bad {}
    foreach id $::check::controls {
        set have [dict keys [dict get $::spec::w($id) states]]
        foreach need {focus disabled} {
            if {$need ni $have} { lappend bad "$id: no $need" }
        }
    }
    return $bad
}

proc check::rule::behavior {body} {
    return [lmap id $::spec::widgets {
        if {[llength [dict get $::spec::w($id) behavior]]} continue
        set id
    }]
}

proc check::rule::motion {body} {
    set bad {}
    foreach v [::check::decls $body transition] {
        foreach {- ms} [regexp -all -inline {(\d+)ms} $v] {
            if {$ms > 120} { lappend bad "transition: $v" }
        }
    }
    return $bad
}

# From measure.tcl: the first control of each scheme is the reference for
# the edges and the height, and the first field for the text inset.
proc check::rule::align {body} {
    if {[catch {::check::measured measure.tcl} text]} { return [list $text] }
    set rows [split [string trimright $text \n] \n]
    set bad {}
    foreach scheme {light dark} {
        set ref {}
        set fref {}
        foreach r $rows {
            lassign $r s cls name m
            if {$s ne $scheme} continue
            if {$ref eq ""} { set ref [list $name $m] }
            lassign $ref rname rm
            foreach k {left right height} {
                if {[dict get $m $k] != [dict get $rm $k]} {
                    lappend bad "$scheme: $name $k [dict get $m $k], $rname [dict get $rm $k]"
                }
            }
            if {$name ni {entry combobox spinbox}} continue
            if {$fref eq ""} { set fref [list $name [dict get $m inset]] }
            if {[dict get $m inset] != [lindex $fref 1]} {
                lappend bad "$scheme: $name text inset [dict get $m inset], [lindex $fref 0] [lindex $fref 1]"
            }
        }
    }
    return $bad
}

# From geom.tcl: the colors that ztk computed for each state equal the
# roles of the rules of the spec (the rules of the state over the rest rule).
# A state can have more than one rule, such as :focus and :focus-visible of a
# list, and all of them hold at the same time.
proc check::rule::drawn {body} {
    if {[catch {::check::measured geom.tcl} geo]} { return [list $geo] }
    set fields {background-color background color color border-color border-color}
    set bad {}
    foreach id $::spec::widgets {
        set rest {}
        set states {}
        foreach {st part sel props} [dict get $::spec::w($id) rules] {
            if {$part ne ""} continue
            if {$st eq "rest"} { set rest $props }
            set of [expr {[dict exists $states $st] ? [dict get $states $st] : $rest}]
            dict set states $st [dict merge $of $props]
        }
        dict for {st want} $states {
            foreach scheme {light dark} {
                set key $id-$scheme-$st
                if {![dict exists $geo $key tstyle]} continue
                set got [dict get $geo $key tstyle]
                if {$got eq ""} continue
                foreach {prop field} $fields {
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
    return $bad
}

# The declarations of the folder tab in ember.css and guide.css.
proc check::rule::tabs {body} {
    set css [::check::readFile ../../src/themes/ember.css]
    set gcss [::check::readFile guide.css]
    set bad {}
    set lt [::check::block $css Label.tab]
    set nt [::check::block $css TNotebook::tab-selected]
    if {$lt eq "" || $nt eq ""} { lappend bad "no Label.tab or TNotebook::tab-selected rule in ember.css" }
    dict for {k v} $lt {
        set n [expr {[dict exists $nt $k] ? [dict get $nt $k] : {none}}]
        if {$n ne $v} { lappend bad "TNotebook::tab-selected $k: $n, Label.tab $v" }
    }
    set gt [::check::block $gcss .tab]
    if {[dict get $gt padding] ne [dict get $lt padding]} {
        lappend bad "guide .tab padding: [dict get $gt padding], Label.tab [dict get $lt padding]"
    }
    set weight [lindex [dict get $gt font] 0]
    if {$weight ne [dict get $lt font-weight]} {
        lappend bad "guide .tab weight: $weight, Label.tab [dict get $lt font-weight]"
    }
    # The inset of the first tab from the edge of its page: one step for all.
    set inset [lindex [dict get [::check::block $css TNotebook::tabs] padding] end]
    set margin [dict get [::check::block $gcss .tabhead] margin-left]
    if {$margin ne $inset} { lappend bad "guide .tabhead margin-left $margin, TNotebook::tabs $inset" }
    return $bad
}

# The spaces of guide.css. The margin of the paper (@page) is in inches,
# not on the scale of the UI.
proc check::rule::layout {body} {
    set steps [::check::scale space]
    set bad {}
    set text [::check::readFile guide.css]
    append text [::check::readFile ../../docs/site/ember.css]
    foreach {- sel decls} [regexp -all -inline {([^\{\}]+)\{([^\}]*)\}} $text] {
        if {[string match *@page* $sel]} continue
        dict for {k v} [::check::tdecls $decls] {
            if {![regexp {^(padding|margin|gap|row-gap|column-gap)(-(top|right|bottom|left))?$} $k]} continue
            foreach x $v {
                if {$x in {auto 0}} continue
                # A margin of minus one line joins a folder tab to its panel.
                if {[string match margin* $k] && $x eq "-[dict get $::spec::lines line]px"} continue
                if {![regexp {^(-?)([0-9.]+)px$} $x -> neg n] || $n ni $steps} {
                    lappend bad "[string trim $sel] { $k: $v }"
                    break
                }
            }
        }
    }
    return [lsort -unique $bad]
}

# The widget commands that shots.tcl found in the running ztk.
proc check::rule::covers {body} {
    if {[catch {::check::measured widgets.tcl} text]} { return [list $text] }
    set have [concat {*}[dict values $::spec::covers]]
    set bad {}
    foreach c [split [string trim $text] \n] {
        if {$c ni $have} { lappend bad "$c has no page" }
    }
    foreach id [dict keys $::spec::covers] {
        if {$id ni $::spec::widgets} { lappend bad "covers names $id, which the spec has not" }
    }
    return $bad
}

# --- Running -------------------------------------------------------------------

# The result of each rule: a dict of rule id and its list of breaks.
# The first line where two texts differ, as "FILE line N: TEXT", or
# nothing when they are equal.
proc check::firstDiff {file want have} {
    if {$want eq $have} return
    set w [split $want \n]
    set h [split $have \n]
    for {set i 0} {$i < max([llength $w], [llength $h])} {incr i} {
        if {[lindex $w $i] ne [lindex $h $i]} {
            return [list "$file line [expr {$i + 1}]: theme.tcl gives \"[lindex $w $i]\", the file has \"[lindex $h $i]\""]
        }
    }
}

proc check::rule::written {body} {
    # theme.tcl gives its texts and writes no file.
    set ::theme_no_write 1
    uplevel #0 [list source [file join $::guide_dir theme.tcl]]
    unset ::theme_no_write
    set bad [::check::firstDiff src/themes/ember.css [::theme::text] [::check::readFile ../../src/themes/ember.css]]
    lappend bad {*}[::check::firstDiff docs/site/ember.css [::theme::site] [::check::readFile ../../docs/site/ember.css]]
    return $bad
}

proc check::run {} {
    variable rules
    set body [css]
    set res {}
    foreach id [dict keys $rules] { dict set res $id [rule::$id $body] }
    return $res
}

if {[info script] eq $::argv0} {
    set res [check::run]
    set fails 0
    foreach {id text} $::check::rules {
        set bad [dict get $res $id]
        if {![llength $bad]} { puts "pass $id"; continue }
        incr fails
        puts "FAIL $id: $text"
        foreach b $bad { puts "     $b" }
    }
    exit [expr {$fails > 0}]
}
