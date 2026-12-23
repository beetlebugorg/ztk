# Checks the contrast of the colors of each theme of src/themes/ with the
# formula of WCAG 2.2: the relative luminance L of each color from its
# sRGB channels, and the ratio (L1 + 0.05) / (L2 + 0.05) of the lighter
# to the darker.
#
# A theme sets its colors as variables in :root, in a block for light,
# one in @media (prefers-color-scheme: dark), and blocks of
# prefers-contrast: more over each. The tool reads them into one map of
# each scheme: light, dark, light-more, dark-more. A later block
# overrides an earlier one, as in the theme engine.
#
# The pairs come from the rules of the theme, so that only colors that
# are used together are checked:
#   - text, 4.5: a rule with color: var(--A) and background-color:
#     var(--B) checks A on B. A var of color in a rule with no background
#     is checked on --bg and --surface.
#   - a part of a control, 3: a var of outline-color, border-color, or
#     outline in a rule of :focus is checked on --bg and --surface, but
#     the ring of a selected tab, which modern.css draws inside the tab,
#     on the background of the tab; the
#     background of ::trough and ::separator on --surface and --bg;
#     the background of ::thumb, ::slider, ::bar, and ::fill on the
#     background of ::trough of the same widget. A part with a border
#     shows its edge with the border (WCAG 1.4.11), so the var of the
#     border stands for its fill.
#   - --danger and --safe as text on --bg and --surface, as an app
#     shows an error or a success (or --danger-text and --safe-text
#     when the theme has them), and the -fg of --danger, --safe,
#     --warn, and --accent on its color.
# A disabled pair counts as text too: a person must read it.
# The light and dark schemes of classic and tk-*, which copy the colors
# of Tk 8.6, are only reported; their schemes of more contrast count.
# A pair whose var the scheme does not set, or that is not a hex color,
# is skipped.
#
#   tclsh tools/theme-contrast.tcl ?-v|-tsv? ?file.css ...?
#
# It prints each pair that fails, with its theme, scheme, ratio, and the
# need, and exits with 1 when one fails. -v prints each pair, and -tsv
# each pair as theme, scheme, var, var, color, color, and need.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval tc {}

# The text of a CSS file with no comments.
proc tc::read {path} {
    set f [open $path]
    fconfigure $f -encoding utf-8
    set s [::read $f]
    close $f
    regsub -all {/\*.*?\*/} $s {} s
    return $s
}

# Splits a CSS text into a list of {prelude body} at the top level.
proc tc::blocks {s} {
    set out {}
    set depth 0
    set start 0
    set pre ""
    set n [string length $s]
    for {set i 0} {$i < $n} {incr i} {
        set c [string index $s $i]
        if {$c eq "\{"} {
            if {$depth == 0} {
                set pre [string trim [string range $s $start [expr {$i - 1}]]]
                set start [expr {$i + 1}]
            }
            incr depth
        } elseif {$c eq "\}"} {
            incr depth -1
            if {$depth == 0} {
                lappend out [list $pre [string range $s $start [expr {$i - 1}]]]
                set start [expr {$i + 1}]
            }
        }
    }
    return $out
}

# The declarations of a body as a dict, name to value.
proc tc::decls {body} {
    set d {}
    foreach part [split $body ";"] {
        if {[regexp {^\s*([-a-zA-Z0-9]+)\s*:\s*(.*?)\s*$} $part -> k v]} {
            dict set d $k $v
        }
    }
    return $d
}

# The maps of the vars of each scheme, and the rules, of one CSS text.
proc tc::parse {s} {
    set light {}
    set dark {}
    set lmore {}
    set dmore {}
    set rules {}
    foreach b [blocks $s] {
        lassign $b pre body
        if {[string match "@media*" $pre]} {
            set isDark [string match "*prefers-color-scheme: dark*" $pre]
            set isMore [string match "*prefers-contrast: more*" $pre]
            if {!$isDark && !$isMore} continue
            foreach ib [blocks $body] {
                lassign $ib ipre ibody
                if {$ipre ne ":root"} {
                    if {$isDark && !$isMore} { lappend rules [list $ipre [decls $ibody] dark] }
                    continue
                }
                set vars {}
                dict for {k v} [decls $ibody] {
                    if {[string match --* $k]} { dict set vars $k $v }
                }
                if {$isDark && $isMore} {
                    set dmore [dict merge $dmore $vars]
                } elseif {$isDark} {
                    set dark [dict merge $dark $vars]
                } else {
                    set lmore [dict merge $lmore $vars]
                }
            }
        } elseif {[string match "@*" $pre]} {
            continue
        } else {
            set d [decls $body]
            if {$pre eq ":root"} {
                dict for {k v} $d {
                    if {[string match --* $k]} { dict set light $k $v }
                }
            } else {
                lappend rules [list $pre $d all]
            }
        }
    }
    set dark [dict merge $light $dark]
    set schemes [dict create light $light dark $dark]
    if {[dict size $lmore]} { dict set schemes light-more [dict merge $light $lmore] }
    if {[dict size $dmore] || [dict size $lmore]} {
        dict set schemes dark-more [dict merge $dark $lmore $dmore]
    }
    return [list $schemes $rules]
}

# The name of the var of a value such as var(--fg), else "".
proc tc::var {v} {
    if {[regexp {^var\((--[-a-z0-9]+)\)$} [string trim $v] -> n]} { return $n }
    return ""
}

# The var of a color in a value such as "2px solid var(--line)".
proc tc::varIn {v} {
    if {[regexp {var\((--[-a-z0-9]+)\)} $v -> n]} { return $n }
    return ""
}

# The list {r g b} of a hex color, else "".
proc tc::rgb {v} {
    set v [string trim $v]
    if {[regexp {^#([0-9a-fA-F]{3})$} $v -> h]} {
        set h [join [lmap c [split $h ""] {string repeat $c 2}] ""]
    } elseif {![regexp {^#([0-9a-fA-F]{6})$} $v -> h]} {
        return ""
    }
    scan $h %2x%2x%2x r g b
    return [list $r $g $b]
}

proc tc::lum {rgb} {
    set l 0.0
    foreach c $rgb w {0.2126 0.7152 0.0722} {
        set c [expr {$c / 255.0}]
        set c [expr {$c <= 0.04045 ? $c / 12.92 : pow(($c + 0.055) / 1.055, 2.4)}]
        set l [expr {$l + $w * $c}]
    }
    return $l
}

proc tc::ratio {a b} {
    set la [lum $a]
    set lb [lum $b]
    if {$la < $lb} { lassign [list $la $lb] lb la }
    return [expr {($la + 0.05) / ($lb + 0.05)}]
}

# The selector without its pseudo-classes, and with only the last
# compound of a descendant: "Frame.banner > Label:disabled" gives
# "Frame.banner > Label".
proc tc::bare {sel} {
    regsub -all {(^|[^:]):[-a-z]+(\([^)]*\))?} $sel {\1} sel
    return [string trim $sel]
}

# The candidates for the background of a selector, nearest first: the
# bare selector, its part (Listbox::item), the widget of its part
# (Listbox), and for "A > B" or "A B", A.
proc tc::bases {sel} {
    set b [bare $sel]
    set out [list $b]
    if {[regexp {^(.*)::[-a-z]+$} $b -> w]} { lappend out $w }
    set parts [regexp -all -inline {[^\s>]+} $b]
    if {[llength $parts] > 1} {
        set last [lindex $parts end]
        lappend out $last
        if {[regexp {^(.*)::[-a-z]+$} $last -> w]} { lappend out $w }
        set outer [lindex $parts end-1]
        lappend out [bare $outer]
    }
    return $out
}

# The var that shows the edge of a part: the var of its border when it
# has one of a width other than 0, else its fill BG.
proc tc::edge {d bg} {
    foreach k {border border-color} {
        if {[dict exists $d $k] && [set v [varIn [dict get $d $k]]] ne ""
                && ![regexp {(^|\s)0(px)?(\s|$)} [dict get $d $k]]} {
            return $v
        }
    }
    return $bg
}

# The pairs {fgVar bgVar need why} of the rules of one scheme. Each
# selector of a list counts on its own.
proc tc::pairs {rules scheme} {
    set flat {}
    foreach r $rules {
        lassign $r sels d only
        if {$only eq "dark" && ![string match dark* $scheme]} continue
        foreach sel [split $sels ","] {
            set sel [string trim $sel]
            if {$sel ne ""} { lappend flat [list $sel $d] }
        }
    }
    # The background var of each bare selector.
    set bgs {}
    foreach r $flat {
        lassign $r sel d
        foreach k {background-color background} {
            if {[dict exists $d $k] && [set v [var [dict get $d $k]]] ne ""} {
                if {$sel eq [bare $sel]} { dict set bgs $sel $v }
            }
        }
    }
    # The declarations of each bare selector, for the rules of a state
    # that keep the border of their base rule.
    set base {}
    foreach r $flat {
        lassign $r sel d
        if {$sel eq [bare $sel]} { dict set base $sel [dict merge [expr {[dict exists $base $sel] ? [dict get $base $sel] : {}}] $d] }
    }
    set out {}
    set thumbs {}
    foreach r $flat {
        lassign $r sel d
        if {$sel ne [bare $sel] && [dict exists $base [bare $sel]]} {
            set d [dict merge [dict get $base [bare $sel]] $d]
        }
        set fg [expr {[dict exists $d color] ? [var [dict get $d color]] : ""}]
        set bg ""
        foreach k {background-color background} {
            if {$bg eq "" && [dict exists $d $k]} { set bg [var [dict get $d $k]] }
        }
        # The color of an indicator is its mark, a part of a control
        # (3): the mark of a check shows only when it is checked, and the
        # knob of a switch in each state.
        set need 4.5
        if {[string match *::indicator* $sel]} {
            set need 3
            if {![regexp {:(checked|indeterminate|selected|alternate)} $sel]
                    && ![string match *.switch* $sel]} {
                set fg ""
            }
        }
        if {$fg ne ""} {
            if {$bg ne ""} {
                lappend out [list $fg $bg $need $sel]
            } elseif {![dict exists $d background-color] && ![dict exists $d background]} {
                set found ""
                foreach c [bases $sel] {
                    if {[dict exists $bgs $c]} { set found [dict get $bgs $c]; break }
                }
                if {$found ne ""} {
                    lappend out [list $fg $found 4.5 $sel]
                } else {
                    foreach b {--bg --surface} { lappend out [list $fg $b 4.5 $sel] }
                }
            }
        }
        if {[string match *:focus* $sel]} {
            foreach k {outline-color outline border-color} {
                if {[dict exists $d $k] && [set v [varIn [dict get $d $k]]] ne ""} {
                    set on {--bg --surface}
                    if {$bg ne "" && $k ne "border-color" && [string match *::tab-selected $sel]} { set on [list $bg] }
                    foreach b $on { lappend out [list $v $b 3 $sel] }
                }
            }
        }
        # A trough or a separator shows its edge with its fill or with a
        # border (WCAG 1.4.11): a border var stands for the fill.
        if {$bg ne "" && [regexp {::(trough|separator)$} [bare $sel]]} {
            foreach b {--surface --bg} { lappend out [list [edge $d $bg] $b 3 $sel] }
        }
        if {$bg ne "" && [regexp {^([A-Za-z]+)::(thumb|slider|bar|fill)$} $sel -> w part]} {
            dict lappend thumbs $w [list $part [edge $d $bg]]
        }
    }
    foreach r $flat {
        lassign $r sel d
        if {[regexp {^([A-Za-z]+)::trough$} $sel -> w] && [dict exists $thumbs $w]
                && [dict exists $d background-color]} {
            set t [var [dict get $d background-color]]
            if {$t eq ""} continue
            foreach pb [dict get $thumbs $w] {
                lassign $pb part fill
                lappend out [list $fill $t 3 "${w}::$part on $sel"]
            }
        }
    }
    # The colors of state that an app uses as text, as gamekit does:
    # each on --bg and --surface, and its -fg on it.
    foreach c {--danger --safe} {
        foreach b {--bg --surface} { lappend out [list $c $b 4.5 "$c as text"] }
    }
    foreach c {--danger --safe --warn --accent} {
        lappend out [list $c-fg $c 4.5 "$c-fg on $c"]
    }
    return [lsort -unique $out]
}

# The themes that copy the colors of Tk 8.6 keep them: their light and
# dark schemes are only reported, and their schemes of more contrast
# must pass.
proc tc::report {theme} {
    return [expr {$theme eq "classic" || [string match tk-* $theme]}]
}

proc tc::check {path verbose} {
    lassign [parse [read $path]] schemes rules
    set theme [file rootname [file tail $path]]
    set fails 0
    dict for {scheme vars} $schemes {
        set seen {}
        foreach p [pairs $rules $scheme] {
            lassign $p a b need sel
            # A theme with --danger-text shows that text with it.
            if {[string match "* as text" $sel] && [dict exists $vars $a-text]} { set a $a-text }
            if {[dict exists $seen $a,$b]} continue
            dict set seen $a,$b 1
            if {$a eq $b || ![dict exists $vars $a] || ![dict exists $vars $b]} continue
            set ca [rgb [dict get $vars $a]]
            set cb [rgb [dict get $vars $b]]
            if {$ca eq "" || $cb eq ""} continue
            set r [ratio $ca $cb]
            set ok [expr {$r >= $need - 1e-9}]
            set only [expr {[report $theme] && $scheme in {light dark}}]
            if {!$ok && !$only} { incr fails }
            if {$verbose == 2} {
                puts [join [list $theme $scheme $a $b [dict get $vars $a] [dict get $vars $b] $need] \t]
            } elseif {!$ok || $verbose} {
                puts [format "%s %-6s %s %-10s %-14s on %-14s %5.2f need %s  (%s)" \
                    [expr {$ok ? "ok  " : ($only ? "note" : "FAIL")}] $theme $scheme "" $a $b $r $need $sel]
            }
        }
    }
    return $fails
}

set verbose 0
if {[lindex $argv 0] in {-v -tsv}} {
    set verbose [expr {[lindex $argv 0] eq "-v" ? 1 : 2}]
    set argv [lrange $argv 1 end]
}
if {![llength $argv]} {
    set dir [file join [file dirname [info script]] .. src themes]
    set argv [lsort [glob -directory $dir *.css]]
}
set fails 0
foreach f $argv { incr fails [tc::check $f $verbose] }
if {$verbose != 2} { puts "theme-contrast: [llength $argv] themes, $fails pairs below the need" }
exit [expr {$fails > 0}]
