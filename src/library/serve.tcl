# The pages of `ztk serve` (src/serve/server.zig): the widget tree of the
# app as HTML, and the patches of the DOM after each event.
#
# Each widget that a geometry manager shows is an element whose id is
# its path. A button is a <button>, an entry an <input>, a label a
# <span>, a check button or a radio button a <label> with an <input>
# (id PATH:in) and a <span> (id PATH:t), and a frame a <div>. A widget
# with no HTML form yet is an empty <div> of its requested size. The
# style of each element is the computed style of its widget, from
# ::ztk::priv::serve::css, as inline CSS, and its classes are tk-CLASS.
#
# pack: each run of slaves on one side is a flexbox in the direction of
# that side, and the slaves after the run are in a cavity box after
# them, as the cavity of the packer. Each slave is in a parcel box that
# grows with -expand and places the slave by -anchor and -fill.
# grid: the master is a CSS grid with a track for each row and column, an
# `fr` track for a weight, and each slave has its cells, its -sticky as
# the self alignment, and its pad as margins.
#
# Each render also records the props of the page: for each element its
# attributes, its inner HTML, its value, and its checked state, and for
# each master the signature of its layout. `diff` renders again and
# gives the changed props as JSON ops; a change of a layout or of the
# set of widgets replaces the whole tree. The browser sends events
# (click, input) with a path; `event` checks the widget and its state
# before it acts, so a page can do only what the user of the window can.
#
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::ztk::priv::serve {
    # The props of the last page or diff.
    variable last {}
    # The props of the render that runs.
    variable props {}
}

proc ::ztk::priv::serve::h {s} {
    string map {& &amp; < &lt; > &gt; \" &quot; ' &#39;} $s
}

# A JSON string.
proc ::ztk::priv::serve::j {s} {
    set s [string map {\\ \\\\ \" \\\" \n \\n \r \\r \t \\t} $s]
    # Other control characters, and the separators that JavaScript
    # does not take in a string.
    set out ""
    foreach c [split $s ""] {
        scan $c %c n
        if {$n < 0x20 || $n == 0x2028 || $n == 0x2029} {
            append out [format \\u%04x $n]
        } else {
            append out $c
        }
    }
    return "\"$out\""
}

proc ::ztk::priv::serve::prop {id kind value} {
    variable props
    dict set props "$id\x1f$kind" $value
}

# The text of a label or button, with the -underline letter in <u>.
proc ::ztk::priv::serve::label {w} {
    set t [$w cget -text]
    if {![catch {$w cget -textvariable} v] && $v ne ""} {
        upvar #0 $v var
        if {[info exists var]} {set t $var}
    }
    set u -1
    catch {set u [$w cget -underline]}
    if {[string is integer -strict $u] && $u >= 0 && $u < [string length $t]} {
        return "[h [string range $t 0 $u-1]]<u>[h [string index $t $u]]</u>[h [string range $t $u+1 end]]"
    }
    return [h $t]
}

proc ::ztk::priv::serve::enabled {w} {
    if {[string match T* [winfo class $w]]} {
        return [expr {![$w instate disabled]}]
    }
    expr {[$w cget -state] ne "disabled"}
}

proc ::ztk::priv::serve::varValue {w opt} {
    set v [$w cget $opt]
    if {$v eq ""} {return ""}
    upvar #0 $v var
    if {[info exists var]} {return $var}
    return ""
}

# The HTML of the widget w and the slaves it manages.
proc ::ztk::priv::serve::node {w} {
    set cls [winfo class $w]
    set id [h $w]
    set css [::ztk::priv::serve::css $w]
    set c "tk-[h $cls]"
    switch -- $cls {
        Button - TButton {
            set dis [expr {![enabled $w]}]
            set in [label $w]
            prop $w inner $in
            prop $w disabled $dis
            prop $w style $css
            return "<button id=\"$id\" class=\"$c\" type=\"button\" style=\"[h $css]\"[expr {$dis ? " disabled" : ""}]>$in</button>"
        }
        Label - TLabel {
            set in [label $w]
            prop $w inner $in
            prop $w style $css
            return "<span id=\"$id\" class=\"$c\" style=\"[h $css]\">$in</span>"
        }
        Entry - TEntry {
            set val [$w get]
            set show [$w cget -show]
            set type [expr {$show eq "" ? "text" : "password"}]
            set dis [expr {![enabled $w]}]
            set ro [expr {[string match T* $cls] ? [$w instate readonly] : [$w cget -state] eq "readonly"}]
            prop $w value $val
            prop $w disabled $dis
            prop $w readonly $ro
            prop $w style $css
            return "<input id=\"$id\" class=\"$c\" type=\"$type\" value=\"[h $val]\" style=\"[h $css]\"[expr {$dis ? " disabled" : ""}][expr {$ro ? " readonly" : ""}]>"
        }
        Checkbutton - TCheckbutton - Radiobutton - TRadiobutton {
            set val [varValue $w -variable]
            if {[string match *Check* $cls]} {
                set type checkbox
                set on [expr {$val eq [$w cget -onvalue]}]
                set name ""
            } else {
                set type radio
                set on [expr {$val eq [$w cget -value]}]
                set name " name=\"[h [$w cget -variable]]\""
            }
            set dis [expr {![enabled $w]}]
            set in [label $w]
            prop $w:in checked $on
            prop $w:in disabled $dis
            prop $w:t inner $in
            prop $w style $css
            return "<label id=\"$id\" class=\"$c\" style=\"[h $css]\"><input id=\"$id:in\" type=\"$type\"$name[expr {$on ? " checked" : ""}][expr {$dis ? " disabled" : ""}]><span id=\"$id:t\">$in</span></label>"
        }
        Frame - TFrame - Toplevel {
            return [container $w $c $css]
        }
    }
    if {$w eq "."} {return [container $w "$c tk-root" $css]}
    prop $w style $css
    set size "width:[winfo reqwidth $w]px;height:[winfo reqheight $w]px"
    return "<div id=\"$id\" class=\"$c tk-unmapped\" title=\"[h $cls]\" style=\"$size\"></div>"
}

proc ::ztk::priv::serve::container {w c css} {
    set id [h $w]
    set ps [pack slaves $w]
    set gs [grid slaves $w]
    prop $w style $css
    if {[llength $ps]} {
        set sig [list pack]
        foreach s $ps {lappend sig $s [pack info $s]}
        prop $w layout $sig
        return "<div id=\"$id\" class=\"$c\" style=\"display:flex;[h $css]\">[packed $ps]</div>"
    }
    if {[llength $gs]} {
        lassign [grid size $w] ncol nrow
        set cols {}
        set rows {}
        set sig [list grid $ncol $nrow]
        for {set i 0} {$i < $ncol} {incr i} {
            set o [grid columnconfigure $w $i]
            lappend cols [track [dict get $o -weight] [dict get $o -minsize]]
            lappend sig $o
        }
        for {set i 0} {$i < $nrow} {incr i} {
            set o [grid rowconfigure $w $i]
            lappend rows [track [dict get $o -weight] [dict get $o -minsize]]
            lappend sig $o
        }
        set html ""
        foreach s [lreverse $gs] {
            set i [grid info $s]
            lappend sig $s $i
            set r [dict get $i -row]
            set k [dict get $i -column]
            set st "grid-row:[expr {$r + 1}] / span [dict get $i -rowspan];grid-column:[expr {$k + 1}] / span [dict get $i -columnspan]"
            set sticky [dict get $i -sticky]
            append st ";justify-self:[self $sticky w e];align-self:[self $sticky n s]"
            append st ";[pads [dict get $i -padx] [dict get $i -pady] margin]"
            append html "<div class=\"tk-cell\" style=\"display:flex;$st\">[node $s]</div>"
        }
        prop $w layout $sig
        set g "display:grid;grid-template-columns:[join $cols { }];grid-template-rows:[join $rows { }]"
        return "<div id=\"$id\" class=\"$c\" style=\"$g;[h $css]\">$html</div>"
    }
    set size ""
    set fw [$w cget -width]
    set fh [$w cget -height]
    if {[string is integer -strict $fw] && $fw > 0} {append size "width:${fw}px;"}
    if {[string is integer -strict $fh] && $fh > 0} {append size "height:${fh}px;"}
    prop $w layout none
    return "<div id=\"$id\" class=\"$c\" style=\"$size[h $css]\"></div>"
}

proc ::ztk::priv::serve::track {weight min} {
    if {$weight > 0} {return "minmax(${min}px,${weight}fr)"}
    if {$min > 0} {return "minmax(${min}px,auto)"}
    return auto
}

# The self alignment of a cell on one axis from -sticky.
proc ::ztk::priv::serve::self {sticky a b} {
    set x [string match *$a* $sticky]
    set y [string match *$b* $sticky]
    if {$x && $y} {return stretch}
    if {$x} {return start}
    if {$y} {return end}
    return center
}

# Margins or paddings from -padx and -pady, each one or two numbers.
proc ::ztk::priv::serve::pads {px py what} {
    lassign [concat $px $px] l r
    if {[llength $px] == 2} {lassign $px l r}
    lassign [concat $py $py] t b
    if {[llength $py] == 2} {lassign $py t b}
    return "$what:[px $t] [px $r] [px $b] [px $l]"
}

proc ::ztk::priv::serve::px {v} {
    if {[string is double -strict $v]} {return "${v}px"}
    return "[winfo pixels . $v]px"
}

# The slaves of a packer, from the first: a run on one side, then the
# cavity with the rest.
proc ::ztk::priv::serve::packed {slaves} {
    if {![llength $slaves]} {return ""}
    set side [dict get [pack info [lindex $slaves 0]] -side]
    set run {}
    while {[llength $slaves] && [dict get [pack info [lindex $slaves 0]] -side] eq $side} {
        lappend run [lindex $slaves 0]
        set slaves [lrange $slaves 1 end]
    }
    set dir [dict get {top column bottom column-reverse left row right row-reverse} $side]
    set vertical [expr {$side in {top bottom}}]
    set html "<div class=\"tk-pack\" style=\"display:flex;flex-direction:$dir;flex:1 1 auto;min-width:0;min-height:0\">"
    foreach s $run {
        set i [pack info $s]
        set fill [dict get $i -fill]
        set grow [expr {[dict get $i -expand] ? 1 : 0}]
        set anchor [dict get $i -anchor]
        # The parcel: along the side it grows with -expand; across it the
        # slave fills or sits at the anchor.
        if {$vertical} {
            set main [expr {[string match *n* $anchor] ? "flex-start" : [string match *s* $anchor] ? "flex-end" : "center"}]
            set cross [expr {$fill in {x both} ? "stretch" : [string match *w* $anchor] ? "flex-start" : [string match *e* $anchor] ? "flex-end" : "center"}]
            set fillmain [expr {$fill in {y both}}]
            set pdir column
        } else {
            set main [expr {[string match *w* $anchor] ? "flex-start" : [string match *e* $anchor] ? "flex-end" : "center"}]
            set cross [expr {$fill in {y both} ? "stretch" : [string match *n* $anchor] ? "flex-start" : [string match *s* $anchor] ? "flex-end" : "center"}]
            set fillmain [expr {$fill in {x both}}]
            set pdir row
        }
        set inner [node $s]
        if {$fillmain} {
            set inner "<div class=\"tk-fill\" style=\"display:flex;flex:1 1 auto\">$inner</div>"
        }
        set pad [pads [dict get $i -padx] [dict get $i -pady] padding]
        append html "<div class=\"tk-parcel\" style=\"display:flex;flex-direction:$pdir;flex:$grow 1 auto;justify-content:$main;align-items:$cross;$pad\">$inner</div>"
    }
    if {[llength $slaves]} {
        set grow 0
        foreach s $slaves {if {[dict get [pack info $s] -expand]} {incr grow}}
        append html "<div class=\"tk-cavity\" style=\"display:flex;flex:$grow 1 auto\">[packed $slaves]</div>"
    }
    append html "</div>"
    return $html
}

# The base sheet: the page has the background of `.`, and the text of a
# label keeps its line breaks.
proc ::ztk::priv::serve::sheet {} {
    set bg [::ztk::priv::serve::css .]
    return [join [list \
        "*{box-sizing:border-box}" \
        "body{margin:0;padding:8px;[h $bg]}" \
        ".tk-root{display:inline-flex}" \
        ".tk-Label,.tk-TLabel,.tk-Button,.tk-TButton{white-space:pre}" \
        ".tk-cell>*,.tk-fill>*{flex:1 1 auto}" \
        "button{cursor:pointer}" \
        "label{display:inline-flex;align-items:center;gap:4px}"] \n]
}

proc ::ztk::priv::serve::render {} {
    variable props {}
    set body [node .]
    prop "" title [wm title .]
    return $body
}

# The whole page.
proc ::ztk::priv::serve::page {} {
    variable last
    set body [render]
    set last $::ztk::priv::serve::props
    set title [h [wm title .]]
    return "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width\"><title>$title</title><style>\n[sheet]\n</style></head><body>$body<script src=\"/ztk-serve.js\"></script></body></html>\n"
}

# The JSON ops that take the page of the last render to the state now.
proc ::ztk::priv::serve::diff {} {
    variable last
    set body [render]
    set now $::ztk::priv::serve::props
    set ops {}
    set full 0
    if {[lsort [dict keys $last]] ne [lsort [dict keys $now]]} {set full 1}
    if {!$full} {
        dict for {k v} $now {
            if {[dict get $last $k] eq $v} continue
            lassign [split $k \x1f] id kind
            switch -- $kind {
                layout {set full 1; break}
                title {lappend ops "{\"op\":\"title\",\"v\":[j $v]}"}
                inner {lappend ops "{\"op\":\"inner\",\"id\":[j $id],\"v\":[j $v]}"}
                value {lappend ops "{\"op\":\"value\",\"id\":[j $id],\"v\":[j $v]}"}
                style {lappend ops "{\"op\":\"attr\",\"id\":[j $id],\"name\":\"style\",\"v\":[j $v]}"}
                checked - disabled - readonly {
                    lappend ops "{\"op\":\"flag\",\"id\":[j $id],\"name\":\"$kind\",\"v\":[expr {$v ? "true" : "false"}]}"
                }
            }
        }
    }
    if {$full} {
        set ops [list "{\"op\":\"html\",\"id\":\".\",\"v\":[j $body]}" "{\"op\":\"title\",\"v\":[j [wm title .]]}"]
    }
    set last $now
    if {![llength $ops]} {return ""}
    return "\[[join $ops ,]\]"
}

# An event of the page: `click` on a button, a check button, or a radio
# button, and `input` with the text of an entry. A widget that does not
# exist, that has another class, or that is disabled gets nothing.
proc ::ztk::priv::serve::event {e w v} {
    if {![string match .* $w] || ![winfo exists $w]} return
    set cls [winfo class $w]
    if {![enabled $w]} return
    switch -- $e {
        click {
            if {$cls ni {Button TButton Checkbutton TCheckbutton Radiobutton TRadiobutton}} return
            set script [list $w invoke]
        }
        input {
            if {$cls ni {Entry TEntry}} return
            if {[string match T* $cls] ? [$w instate readonly] : [$w cget -state] eq "readonly"} return
            set script [list apply {{w v} {$w delete 0 end; $w insert 0 $v}} $w $v]
        }
        default return
    }
    if {[catch {uplevel #0 $script} msg opts]} {
        catch {::bgerror $msg}
    }
    return
}
