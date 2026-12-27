# The names that a Tk script expects at the start: the package Tk, the
# variables tk_version, tk_patchLevel, and tk_strictMotif, and the small commands of the
# Tk library that a well-known app calls. src/cmds.zig evaluates this
# file after the commands of ztk. The Tk release follows the Tcl
# release of the interp: Tk 9.1.0 with Tcl 9.1 (the default of the ztk
# program), Tk 9.0.4 with Tcl 9.0 (the libztk of -Dtcl-api=9.0, ztk#883),
# and Tk 8.6.16 with Tcl 8.6 (ztk --tcl 8.6). Tk 9 also gives the package
# under the name tk.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

# tk_version is a string, as Tk sets it: _tkinter of Python compares it
# with the string TK_VERSION of tk.h, and gives a float for a value of
# the type double (ztk#884). format gives a string with no number type.
if {[info tclversion] eq "9.0"} {
    set ::tk_version [format %s 9.0]
    set ::tk_patchLevel 9.0.4
    package provide Tk 9.0.4
    package provide tk 9.0.4
    package provide Ttk 9.0.4
    package provide ttk 9.0.4
} elseif {[string match 9.* [info tclversion]]} {
    set ::tk_version [format %s 9.1]
    set ::tk_patchLevel 9.1.0
    package provide Tk 9.1.0
    package provide tk 9.1.0
    package provide Ttk 9.1.0
    package provide ttk 9.1.0
} else {
    set ::tk_version [format %s 8.6]
    set ::tk_patchLevel 8.6.16
    package provide Tk 8.6.16
    package provide Ttk 8.6.16
}
# Tk sets tk_strictMotif to 0 at the start. A script that sets it to 1
# asks for the look of Motif in the file dialog and the menus.
if {![info exists ::tk_strictMotif]} { set ::tk_strictMotif 0 }

namespace eval ::tk {}

# The word breaks of Tk 9.1: the same places as the tcl_* word procs. An
# index below 0 is -1, and a result below 0 is the empty string. The other
# word commands (src/widgets/textwords.zig) and the cluster commands
# (src/cluster.zig) are built in, as in Tk with ICU.
if {[string match 9.* [info tclversion]]} {
    # The base_icon array of `wm iconbadge` on X11 lives here, as in Tk 9.
    namespace eval ::tk::icons {}
    foreach {name base} {
        wordBreakBefore tcl_wordBreakBefore wordBreakAfter tcl_wordBreakAfter
    } {
        proc ::tk::$name {str start {locale {}}} [string map [list BASE $base] {
            if {$start < 0} {set start -1}
            set r [BASE $str $start]
            if {$r < 0} {return ""}
            return $r
        }]
    }
    unset name base
}

# `tk::build-info ?option?` of Tk 9 (TIP 599, tkWindow.c): with no
# option, the release and the marks of the build; with patchlevel or
# version, that part; with another name, 1 when the build has that
# mark. The build of ztk has no mark of a C compiler, so each mark is 0.
if {[string match 9.* [info tclversion]]} {
    proc ::tk::build-info {args} {
        if {[llength $args] > 1} {
            return -code error -errorcode {TCL WRONGARGS} \
                {wrong # args: should be "tk::build-info ?option?"}
        }
        switch -- [lindex $args 0] {
            "" {return $::tk_patchLevel+ztk}
            patchlevel {return $::tk_patchLevel}
            version {return $::tk_version}
            commit {return ztk}
            compiler {return ""}
            default {return 0}
        }
    }
}

# Gives the text with no ampersand and the index of the character after
# the first single ampersand, or -1. A double ampersand is one literal
# ampersand. For example, "&File" gives {File 0}.
proc ::tk::UnderlineAmpersand {text} {
    set out ""
    set idx -1
    set n [string length $text]
    for {set i 0} {$i < $n} {incr i} {
        set c [string index $text $i]
        if {$c eq "&"} {
            if {[string index $text [expr {$i + 1}]] eq "&"} {
                append out &
                incr i
                continue
            }
            if {$idx < 0} {set idx [string length $out]}
            continue
        }
        append out $c
    }
    return [list $out $idx]
}

# Sets -text and -underline of a widget from a text with an ampersand.
proc ::tk::SetAmpText {widget text} {
    lassign [UnderlineAmpersand $text] t idx
    $widget configure -text $t -underline $idx
}

# Makes a widget of a class with a -text that has an ampersand. Alt and
# the underlined letter invoke the widget. Gives the path.
proc ::tk::AmpWidget {class path args} {
    set opts {}
    foreach {k v} $args {
        if {$k eq "-text"} {
            lassign [UnderlineAmpersand $v] t idx
            lappend opts -text $t -underline $idx
        } else {
            lappend opts $k $v
        }
    }
    $class $path {*}$opts
    if {$class in {button ttk::button checkbutton ttk::checkbutton radiobutton ttk::radiobutton}} {
        bind $path <<AltUnderlined>> [list $path invoke]
    }
    return $path
}

# Runs a menu command with a -label that has an ampersand: for example
# `::tk::AmpMenuArgs .m add command -label &Open`.
proc ::tk::AmpMenuArgs {widget add type args} {
    set opts {}
    foreach {k v} $args {
        if {$k eq "-label"} {
            lassign [UnderlineAmpersand $v] t idx
            lappend opts -label $t -underline $idx
        } else {
            lappend opts $k $v
        }
    }
    $widget $add $type {*}$opts
}

proc ::tk::mc {args} {
    uplevel 1 [list ::msgcat::mc {*}$args]
}

# Puts a toplevel at the center of the screen, at the pointer
# (place "pointer"), or at the center of a widget (place "widget").
proc ::tk::PlaceWindow {w {place ""} {anchor ""}} {
    update idletasks
    set ww [winfo reqwidth $w]
    set wh [winfo reqheight $w]
    if {$place eq "pointer"} {
        set x [expr {[winfo pointerx $w] - $ww / 2}]
        set y [expr {[winfo pointery $w] - $wh / 2}]
    } elseif {$place eq "widget" && [winfo exists $anchor] && [winfo ismapped $anchor]} {
        set x [expr {[winfo rootx $anchor] + ([winfo width $anchor] - $ww) / 2}]
        set y [expr {[winfo rooty $anchor] + ([winfo height $anchor] - $wh) / 2}]
    } else {
        set x [expr {([winfo screenwidth $w] - $ww) / 2}]
        set y [expr {([winfo screenheight $w] - $wh) / 2}]
    }
    wm geometry $w +[expr {max($x, 0)}]+[expr {max($y, 0)}]
    wm deiconify $w
}

# The two deltas in the %D of <TouchpadScroll>, as a list: the manual
# page of bind in Tk 9 puts X in the high 16 bits and Y in the low 16
# bits, each with its sign.
# The scaling helpers of the Tk 9 library (ztk#1064). The percent is the
# points of `tk scaling` as a percent of 96 dpi, to the nearest step of 25;
# ScaleNum scales a number of pixels by `tk scaling`. ztk keeps `tk
# scaling` in logical pixels (96/72 by default) and applies the scale of
# the screen itself, so at the default both give 100 percent and the
# number unchanged: a size is not scaled two times. A script that sets
# `tk scaling` gets the sizes of Tk.
if {[string match 9.* [info tclversion]]} {
    proc ::tk::ScalingPct {} {
        variable scalingPct
        set pct [expr {[tk scaling] * 75}]
        # The smallest step of 25 with pct below the step plus 12.5.
        set scalingPct [expr {max(25, 25 * (int(floor(($pct - 12.5) / 25)) + 1))}]
        return $scalingPct
    }
    proc ::tk::ScaleNum {num} {
        return [expr {round($num * [tk scaling] * 0.75)}]
    }
    ::tk::ScalingPct
}

proc ::tk::PreciseScrollDeltas {packed} {
    # The flip of the top bit turns the low half into an offset from 0x8000.
    set y [expr {(($packed & 0xffff) ^ 0x8000) - 0x8000}]
    return [list [expr {$packed >> 16}] $y]
}

# Moves the focus to a widget, as the Tab key does. The old widget gets
# <<TraverseOut>> before the move, and the new one <<TraverseIn>> after
# it. The class binding of <<TraverseIn>> of an entry selects its text.
# A readonly combobox shows a choice, not a text to edit, so it gets no
# selection.
proc ::tk::TabToWindow {w} {
    set old [focus]
    if {$old ne ""} {event generate $old <<TraverseOut>>}
    if {![winfo exists $w]} return
    focus $w
    event generate $w <<TraverseIn>>
}

# Inserts typed text at the insert mark of a text widget, as the class
# binding <Key> does: a selection that holds the insert mark is deleted
# first, in one undo step with the insert, and the view shows the mark.
# Apps call it from their own key bindings.
proc ::tk::TextInsert {w s} {
    if {$s eq "" || [$w cget -state] eq "disabled"} return
    ::ztk::priv::text insert $w $s
}

# The other private procs of the class Text of Tk 8.6 (library/text.tcl
# of Tk, BSD-style license), for apps that call them from their own
# bindings (#1491). Each follows the proc of Tk 8.6. The class bindings
# of ztk are in textbind.zig and do not call them. The anchor of the
# selection is the mark tk::anchor1 of those bindings.
namespace eval ::tk {
    variable Priv
    foreach {k v} {selectMode char mouseMoved 0 pressX 0 prevPos "" textPosOrig "" x 0 y 0} {
        if {![info exists Priv($k)]} {set Priv($k) $v}
    }
}

proc ::tk::TextAnchor {w} {return tk::anchor1}

# The index of the gap between two characters nearest to x and y.
proc ::tk::TextClosestGap {w x y} {
    set pos [$w index @$x,$y]
    set bbox [$w bbox $pos]
    if {$bbox eq ""} {return $pos}
    if {$y < [lindex [$w dlineinfo $pos] 1] || $x - [lindex $bbox 0] < [lindex $bbox 2] / 2} {
        return $pos
    }
    $w index "$pos + 1 char"
}

proc ::tk::TextButton1 {w x y} {
    variable Priv
    set Priv(selectMode) char
    set Priv(mouseMoved) 0
    set Priv(pressX) $x
    set a [TextAnchor $w]
    $w mark set insert [TextClosestGap $w $x $y]
    $w mark set $a insert
    set bbox [$w bbox [$w index $a]]
    $w mark gravity $a [expr {$bbox ne "" && $x > [lindex $bbox 0] ? "right" : "left"}]
    focus $w
    if {[$w cget -autoseparators]} {$w edit separator}
}

# Selects from the anchor to x and y, by characters, words, or lines
# as Priv(selectMode) says.
proc ::tk::TextSelectTo {w x y {extend 0}} {
    variable Priv
    set a [TextAnchor $w]
    set cur [TextClosestGap $w $x $y]
    if {[catch {$w index $a}]} {$w mark set $a $cur}
    if {[$w compare $cur != $a] || abs($Priv(pressX) - $x) >= 3} {set Priv(mouseMoved) 1}
    switch -- $Priv(selectMode) {
        char {
            if {[$w compare $cur < $a]} {
                set first $cur; set last $a
            } else {
                set first $a; set last $cur
            }
        }
        word {
            if {[$w mark gravity $a] eq "right"} {
                set first $a; set last "$a + 1c"
            } else {
                set first "$a - 1c"; set last $a
            }
            if {[$w compare $cur < $first]} {
                set first $cur
            } elseif {[$w compare $cur > $last]} {
                set last $cur
            }
            set first [TextPrevPos $w "$first + 1c" tcl_wordBreakBefore]
            set last [TextNextPos $w "$last - 1c" tcl_wordBreakAfter]
        }
        line {
            set first "$a linestart"; set last "$a lineend"
            if {[$w compare $cur < $first]} {
                set first "$cur linestart"
            } elseif {[$w compare $cur > $last]} {
                set last "$cur lineend"
            }
            set first [$w index $first]
            set last [$w index "$last + 1c"]
        }
    }
    if {$Priv(mouseMoved) || $Priv(selectMode) ne "char"} {
        $w tag remove sel 0.0 end
        $w mark set insert $cur
        $w tag add sel $first $last
        $w tag remove sel $last end
        update idletasks
    }
}

# Extends the selection from the anchor to INDEX.
proc ::tk::TextKeyExtend {w index} {
    set a [TextAnchor $w]
    set cur [$w index $index]
    if {[catch {$w index $a}]} {$w mark set $a $cur}
    if {[$w compare $cur < $a]} {
        set first $cur; set last $a
    } else {
        set first $a; set last $cur
    }
    $w tag remove sel 0.0 $first
    $w tag add sel $first $last
    $w tag remove sel $last end
}

# Inserts the PRIMARY selection at x and y, in one undo step.
proc ::tk::TextPasteSelection {w x y} {
    $w mark set insert [TextClosestGap $w $x $y]
    if {![catch {GetSelection $w PRIMARY} sel]} {
        set sep [$w cget -autoseparators]
        if {$sep} {$w configure -autoseparators 0; $w edit separator}
        $w insert insert $sel
        if {$sep} {$w edit separator; $w configure -autoseparators 1}
    }
    if {[$w cget -state] eq "normal"} {focus $w}
}

# Scrolls while the pointer (Priv(x), Priv(y)) is outside the window
# during a drag, and extends the selection, every 50 ms.
proc ::tk::TextAutoScan {w} {
    variable Priv
    if {![winfo exists $w]} return
    if {$Priv(y) >= [winfo height $w]} {
        $w yview scroll [expr {1 + $Priv(y) - [winfo height $w]}] pixels
    } elseif {$Priv(y) < 0} {
        $w yview scroll [expr {-1 + $Priv(y)}] pixels
    } elseif {$Priv(x) >= [winfo width $w]} {
        $w xview scroll 2 units
    } elseif {$Priv(x) < 0} {
        $w xview scroll -2 units
    } else {
        return
    }
    TextSelectTo $w $Priv(x) $Priv(y)
    set Priv(afterId) [after 50 [list tk::TextAutoScan $w]]
}

# Moves the insert mark to POS, clears the selection, and shows the mark.
proc ::tk::TextSetCursor {w pos} {
    if {[$w compare $pos == end]} {set pos {end - 1 chars}}
    $w mark set insert $pos
    $w tag remove sel 1.0 end
    $w see insert
    if {[$w cget -autoseparators]} {$w edit separator}
}

# Moves the insert mark to NEW and selects from the anchor, as Shift
# with a move key does.
proc ::tk::TextKeySelect {w new} {
    set a [TextAnchor $w]
    if {[$w tag nextrange sel 1.0 end] eq ""} {
        if {[$w compare $new < insert]} {
            $w tag add sel $new insert
        } else {
            $w tag add sel insert $new
        }
        $w mark set $a insert
    } else {
        if {[catch {$w index $a}]} {$w mark set $a insert}
        if {[$w compare $new < $a]} {
            set first $new; set last $a
        } else {
            set first $a; set last $new
        }
        $w tag remove sel 1.0 $first
        $w tag add sel $first $last
        $w tag remove sel $last end
    }
    $w mark set insert $new
    $w see insert
    update idletasks
}

# Puts the anchor at the end of the selection that is far from INDEX.
proc ::tk::TextResetAnchor {w index} {
    if {[$w tag ranges sel] eq ""} return
    set m [TextAnchor $w]
    set a [$w index $index]
    set b [$w index sel.first]
    set c [$w index sel.last]
    if {[$w compare $a < $b]} {$w mark set $m sel.last; return}
    if {[$w compare $a > $c]} {$w mark set $m sel.first; return}
    scan $a %d.%d lineA chA
    scan $b %d.%d lineB chB
    scan $c %d.%d lineC chC
    if {$lineB < $lineC + 2} {
        set total [string length [$w get $b $c]]
        if {$total <= 2} return
        $w mark set $m [expr {[string length [$w get $b $a]] < $total / 2 ? "sel.last" : "sel.first"}]
        return
    }
    $w mark set $m [expr {$lineA - $lineB < $lineC - $lineA ? "sel.last" : "sel.first"}]
}

# 1 when the insert mark is in the selection.
proc ::tk::TextCursorInSelection {w} {
    expr {[llength [$w tag ranges sel]] && [$w compare sel.first <= insert] && [$w compare sel.last >= insert]}
}

# The index N display lines from the insert mark, at the column where
# a run of up and down moves started.
proc ::tk::TextUpDownLine {w n} {
    variable Priv
    set i [$w index insert]
    if {$Priv(prevPos) ne $i} {set Priv(textPosOrig) $i}
    set lines [$w count -displaylines $Priv(textPosOrig) $i]
    set new [$w index "$Priv(textPosOrig) + [expr {$lines + $n}] displaylines"]
    set Priv(prevPos) $new
    if {[$w compare $new == "end display lineend"] || [$w compare $new == "insert display linestart"]} {
        set Priv(textPosOrig) $new
    }
    return $new
}

# The start of the paragraph before POS: a line after an empty line,
# past its leading blanks.
proc ::tk::TextPrevPara {w pos} {
    set pos [$w index "$pos linestart"]
    while 1 {
        if {([$w get "$pos - 1 line"] eq "\n" && [$w get $pos] ne "\n") || $pos eq "1.0"} {
            if {[regexp -indices -- {^[ \t]+(.)} [$w get $pos "$pos lineend"] -> index]} {
                set pos [$w index "$pos + [lindex $index 0] chars"]
            }
            if {[$w compare $pos != insert] || [lindex [split $pos .] 0] == 1} {return $pos}
        }
        set pos [$w index "$pos - 1 line"]
    }
}

# The start of the paragraph after START.
proc ::tk::TextNextPara {w start} {
    set pos [$w index "$start linestart + 1 line"]
    while {[$w get $pos] ne "\n"} {
        if {[$w compare $pos == end]} {return [$w index "end - 1c"]}
        set pos [$w index "$pos + 1 line"]
    }
    while {[$w get $pos] eq "\n"} {
        set pos [$w index "$pos + 1 line"]
        if {[$w compare $pos == end]} {return [$w index "end - 1c"]}
    }
    if {[regexp -indices -- {^[ \t]+(.)} [$w get $pos "$pos lineend"] -> index]} {
        return [$w index "$pos + [lindex $index 0] chars"]
    }
    return $pos
}

# Scrolls by COUNT pages and gives the index at the old place of the
# insert mark on the screen.
proc ::tk::TextScrollPages {w count} {
    set bbox [$w bbox insert]
    $w yview scroll $count pages
    if {$bbox eq ""} {return [$w index @[expr {[winfo height $w] / 2}],0]}
    # The left edge of a character can be between two pixels: the next pixel
    # is in the character.
    return [$w index @[expr {[lindex $bbox 0] + 1}],[lindex $bbox 1]]
}

# Swaps the two characters before the insert mark, or around it.
proc ::tk::TextTranspose {w} {
    set pos insert
    if {[$w compare $pos != "$pos lineend"]} {set pos [$w index "$pos + 1 char"]}
    set new [$w get "$pos - 1 char"][$w get "$pos - 2 char"]
    if {[$w compare "$pos - 1 char" == 1.0]} return
    set sep [$w cget -autoseparators]
    if {$sep} {$w configure -autoseparators 0; $w edit separator}
    $w delete "$pos - 2 char" $pos
    $w insert insert $new
    $w see insert
    if {$sep} {$w edit separator; $w configure -autoseparators $sep}
}

# The end of the word at or after START; on Windows and in Tk 9, the
# start of the next word.
proc ::tk::TextNextWord {w start} {
    if {[string match 9.* [info tclversion]]} {
        return [TextNextPos $w [TextNextPos $w $start tk::endOfWord] tk::startOfNextWord]
    }
    if {[tk windowingsystem] eq "win32"} {
        return [TextNextPos $w [TextNextPos $w $start tcl_endOfWord] tcl_startOfNextWord]
    }
    TextNextPos $w $start tcl_endOfWord
}

# The first index after START where OP, such as tcl_endOfWord, finds a place.
proc ::tk::TextNextPos {w start op} {
    set text ""
    set cur $start
    while {[$w compare $cur < end]} {
        append text [$w get -displaychars $cur "$cur lineend + 1c"]
        set pos [$op $text 0]
        if {$pos ne "" && $pos >= 0} {return [$w index "$start + $pos display chars"]}
        set cur [$w index "$cur lineend +1c"]
    }
    return end
}

# The last index before START where OP, such as tcl_startOfPreviousWord, finds a place.
proc ::tk::TextPrevPos {w start op} {
    set text ""
    set cur $start
    while {[$w compare $cur > 0.0]} {
        set text [$w get -displaychars "$cur linestart - 1c" $cur]$text
        set pos [$op $text end]
        if {$pos ne "" && $pos >= 0} {return [$w index "$cur linestart - 1c + $pos display chars"]}
        set cur [$w index "$cur linestart - 1c"]
    }
    return 0.0
}

proc ::tk::TextScanMark {w x y} {
    variable Priv
    $w scan mark $x $y
    set Priv(x) $x
    set Priv(y) $y
    set Priv(mouseMoved) 0
}

proc ::tk::TextScanDrag {w x y} {
    variable Priv
    if {$x != $Priv(x) || $y != $Priv(y)} {set Priv(mouseMoved) 1}
    if {$Priv(mouseMoved)} {$w scan dragto $x $y}
}

# The text of the selection SEL, such as PRIMARY or CLIPBOARD. An error
# when the selection is empty or has no text.
proc ::tk::GetSelection {w {sel PRIMARY}} {
    if {[catch {selection get -displayof $w -selection $sel} txt]} {
        return -code error -errorcode {TK SELECTION NONE} "could not find default selection"
    }
    return $txt
}

proc ::tk_textCopy {w} {event generate $w <<Copy>>}
proc ::tk_textCut {w} {event generate $w <<Cut>>}
proc ::tk_textPaste {w} {event generate $w <<Paste>>}

# The bell of the display. ztk has no sound, so it does nothing. The
# arguments are checked as Tk_BellObjCmd of tkCmds.c does (follows
# tkCmds.c, Tk_BellObjCmd, core-8-6-16): at most three
# words, -nice any number of times, and -displayof with a window.
proc ::bell {args} {
    set usage {wrong # args: should be "bell ?-displayof window? ?-nice?"}
    if {[llength $args] > 3} {return -code error -errorcode {TCL WRONGARGS} $usage}
    for {set i 0} {$i < [llength $args]} {incr i} {
        set k [lindex $args $i]
        set m [lsearch -all -inline -glob {-displayof -nice} $k*]
        if {$k eq "" || [llength $m] != 1} {
            return -code error -errorcode [list TCL LOOKUP INDEX option $k] "bad option \"$k\": must be -displayof or -nice"
        }
        if {[lindex $m 0] eq "-displayof"} {
            if {[incr i] >= [llength $args]} {return -code error -errorcode {TCL WRONGARGS} $usage}
            set w [lindex $args $i]
            if {![winfo exists $w]} {return -code error -errorcode [list TK LOOKUP WINDOW $w] "bad window path name \"$w\""}
        }
    }
}

namespace eval ::ttk {}

# Opens or closes an item of a tree view, as a click on its arrow does:
# <<TreeviewOpen>> before an open and <<TreeviewClose>> after a close,
# with the item as the data of the event (ttk::treeview of Tk 9.1).
namespace eval ::ttk::treeview {}
proc ::ttk::treeview::ToggleOpenState {w item} {
    if {[$w item $item -open]} {
        $w item $item -open 0
        event generate $w <<TreeviewClose>> -data $item
    } else {
        event generate $w <<TreeviewOpen>> -data $item
        if {[winfo exists $w] && [$w exists $item]} {$w item $item -open 1}
    }
}

# The cursor of a name of ttk: busy, text, link, and the other names of
# the ttk::cursor manual page. Other names are cursors of Tk already.
proc ::ttk::cursor {name} {
    set map {
        standard left_ptr busy watch wait watch text xterm link hand2
        crosshair crosshair hresize sb_h_double_arrow vresize sb_v_double_arrow
        nresize top_side sresize bottom_side eresize right_side wresize left_side
        neresize top_right_corner nwresize top_left_corner
        seresize bottom_right_corner swresize bottom_left_corner
        move fleur none none
    }
    if {[dict exists $map $name]} {return [dict get $map $name]}
    return $name
}

proc ::ttk::setCursor {w name} {
    $w configure -cursor [::ttk::cursor $name]
}

proc ::ttk::saveCursor {w var name} {
    upvar 1 $var saved
    set saved [$w cget -cursor]
    $w configure -cursor [::ttk::cursor $name]
}

# The state array of the Tk library. Old scripts reach it as the global
# tkPriv after ::tk::unsupported::ExposePrivateVariable.
namespace eval ::tk {
    variable Priv
    array set Priv {}
}
namespace eval ::tk::unsupported {}
# The procs of the application on macOS, such as ::tk::mac::Quit and
# ::tk::mac::OpenDocument, live here, as in Tk on Aqua. ztk calls them on
# each platform, so the namespace is always there.
namespace eval ::tk::mac {}

proc ::tk::unsupported::ExposePrivateVariable {args} {
    foreach name $args {
        if {$name eq "tkPriv"} {
            uplevel #0 [list upvar #0 ::tk::Priv tkPriv]
        }
    }
}

proc ::tk::unsupported::ExposePrivateCommand {args} {}

# The subcommands of `tk` that are Tcl: appname, busy, caret,
# fontchooser, inactive, and useinputmethods. The command of ztk has
# scaling and windowingsystem, and it gives the message for a bad name.
namespace eval ::ztk::priv {
    variable tkstate
    # The name of the app starts as the name of ".": the name of the
    # script, as in wish.
    array set tkstate [list appname [winfo name .] useinputmethods 0]
    variable busy {}
    variable fontchooser
    array set fontchooser {-parent . -title {} -font {} -command {} -visible 0}
}
rename ::tk ::ztk::priv::tk_core

# `tk` is a namespace ensemble, as in Tk 8.6 and 9, so a script can add
# a subcommand to its map (ztk#1066). The subcommands of Zig go to the
# core command with their name; the others are procs of this file.
proc ::ztk::priv::tk_windowingsystem {args} {
    if {[llength $args] == 0 && [info exists ::ztk::priv::windowingsystem]} {
        return $::ztk::priv::windowingsystem
    }
    return [uplevel 1 [list ::ztk::priv::tk_core windowingsystem {*}$args]]
}
namespace eval ::tk {
    # The map has the subcommands of Tk, so the error of a wrong name
    # lists them as wish does. The -unknown handler gives the
    # subcommands of ztk alone.
    namespace ensemble create -command ::tk -map {
        appname ::ztk::priv::tk_appname
        busy ::ztk::priv::tk_busy
        caret ::ztk::priv::tk_caret
        fontchooser ::ztk::priv::tk_fontchooser
        inactive ::ztk::priv::tk_inactive
        scaling {::ztk::priv::tk_core scaling}
        useinputmethods ::ztk::priv::tk_useinputmethods
        windowingsystem ::ztk::priv::tk_windowingsystem
    } -unknown ::ztk::priv::tk_unknown
}

# The subcommands of ztk in `tk`: the command for a name, or an empty
# list for the error of the ensemble.
proc ::ztk::priv::tk_unknown {ens sub args} {
    if {$sub in {accessible appdata documents insets touchscreen}} {
        return [list ::ztk::priv::tk_core $sub]
    }
    return {}
}

# `tk systray` and `tk sysnotify` of Tk 9 (ztk#1065). They check their
# arguments and keep the options as Tk does. `ztk::tray` shows the icon
# and `ztcl::notify` the notification. With no tray or no service for
# notifications, they show nothing, and a script of Tk 9 still runs. The
# messages are those of wish 9.1, from the Tk library file systray.tcl
# (docs/references/tk.md).
if {[string match 9.* [info tclversion]]} {
    namespace eval ::tk::systray {
        variable created 0
        variable current {}
        variable icon {}
        namespace export create configure destroy exists
        namespace ensemble create
    }
    proc ::tk::systray::Check {words single} {
        set n [llength $words]
        foreach {opt v} $words {
            if {$opt ni {-image -text -button1 -button3}} {
                return -code error -errorcode {TK SYSTRAY OPTION} "unknown option \"$opt\": must be -image, -text, -button1 or -button3"
            }
        }
        if {$n % 2 && !($n == 1 && $single)} {
            return -code error -errorcode {TK SYSTRAY OPTION} "missing value for option \"[lindex $words end]\""
        }
    }
    proc ::tk::systray::Image {words} {
        if {[dict exists $words -image] && [dict get $words -image] ni [image names]} {
            return -code error -errorcode [list TK LOOKUP IMAGE [dict get $words -image]] "image \"[dict get $words -image]\" does not exist"
        }
    }
    # Sends the options to the tray of the system.
    proc ::tk::systray::Show {} {
        variable current
        variable icon
        set o [list -image [dict get $current -image] -tooltip [dict get $current -text]]
        if {$icon ne ""} {
            ::ztk::tray configure $icon {*}$o
        } elseif {[::ztk::has tray]} {
            # A desktop with no session bus gives an error.
            catch {set icon [::ztk::tray create {*}$o -command {::tk::systray::Click %a}]}
        }
    }
    # The second click of a double click is a press of button 1 of its
    # own on macOS. On Linux `double` is the middle button.
    proc ::tk::systray::Click {action} {
        variable current
        if {$action eq "click" || ($action eq "double" && [tk windowingsystem] eq "aqua")} {
            uplevel #0 [dict get $current -button1]
        } elseif {$action eq "menu"} {
            uplevel #0 [dict get $current -button3]
        }
    }
    proc ::tk::systray::create {args} {
        variable created
        variable current
        if {$created} {
            return -code error -errorcode {TK SYSTRAY CREATE} "only one system tray icon supported per interpeter"
        }
        Check $args 0
        if {![dict exists $args -image]} {
            return -code error -errorcode {TK SYSTRAY CREATE} "missing required option \"-image\""
        }
        Image $args
        set current [dict merge {-image "" -text "" -button1 "" -button3 ""} $args]
        set created 1
        Show
        return
    }
    proc ::tk::systray::configure {args} {
        variable created
        variable current
        if {!$created} {
            return -code error -errorcode {TK SYSTRAY CREATE} "systray not created"
        }
        Check $args 1
        if {[llength $args] == 0} { return $current }
        if {[llength $args] == 1} { return [dict get $current [lindex $args 0]] }
        Image $args
        set current [dict merge $current $args]
        Show
        return
    }
    proc ::tk::systray::destroy {} {
        variable created
        variable current
        variable icon
        if {!$created} {
            return -code error -errorcode {TK SYSTRAY DESTROY} "systray not created"
        }
        if {$icon ne ""} {::ztk::tray destroy $icon}
        set created 0
        set current {}
        set icon {}
        return
    }
    proc ::tk::systray::exists {} {
        variable created
        return $created
    }
    proc ::tk::Sysnotify {title message} {
        # On Windows a notification comes from the tray icon, so it needs
        # one (sysnotify-2.1 of Tk 9.1).
        if {[tk windowingsystem] eq "win32" && !$::tk::systray::created} {
            return -code error "must create a system tray icon with the \"tk systray\" command first"
        }
        # A notification needs a title, and has room for 256 bytes of it
        # and 4096 of the message. As in Tk, a refusal is no error.
        if {$title eq ""} {set title [tk appname]}
        catch {ztcl::notify [string range $title 0 63] -body [string range $message 0 1023]}
        return
    }
    namespace ensemble configure ::tk -map [dict merge [namespace ensemble configure ::tk -map] {systray ::tk::systray sysnotify ::tk::Sysnotify attribtable ::ztk::priv::attribtable}]
    # `::tk::pkgconfig` of Tk 9.1 (src/pkgconfig.zig).
    rename ::ztk::priv::tk_pkgconfig ::tk::pkgconfig
}

proc ::ztk::priv::tk_appname {args} {
    variable tkstate
    if {[llength $args] > 1} {return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"tk appname ?newName?\""}
    if {[info exists tkstate(safe)]} {return -code error "appname not accessible in a safe interpreter"}
    if {[llength $args] == 1} {
        set name [lindex $args 0]
        # On a shared display the name is ` #2` and so on when another
        # app has it, as in Tk.
        if {[::ztk::priv::display on]} {set name [::ztk::priv::display register $name]}
        set tkstate(appname) $name
        ::ztk::priv::appname $name
        if {[info commands ::send] eq ""} {::ztk::priv::sendDefine}
        ::ztk::priv::sendTrace
    }
    return $tkstate(appname)
}

# `?-displayof window?` at the front of ARGS: gives the other words.
proc ::ztk::priv::tk_displayof {args} {
    if {[lindex $args 0] ne "-displayof"} { return $args }
    if {[llength $args] < 2} { return -code error "value for \"-displayof\" missing" }
    if {![winfo exists [lindex $args 1]]} { return -code error -errorcode [list TK LOOKUP WINDOW [lindex $args 1]] "bad window path name \"[lindex $args 1]\"" }
    return [lrange $args 2 end]
}

# `tk inactive`: the milliseconds since the last input of the user, from
# the clock of the app (`ztk::priv::display inactive`).
proc ::ztk::priv::tk_inactive {args} {
    set args [tk_displayof {*}$args]
    if {[llength $args] > 1} {
        return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"tk inactive ?-displayof window? ?reset?\""
    }
    if {[llength $args] == 1} {
        if {[lindex $args 0] ne "reset"} {
            return -code error -errorcode [list TCL LOOKUP INDEX option [lindex $args 0]] "bad option \"[lindex $args 0]\": must be reset"
        }
        variable tkstate
        if {[info exists tkstate(safe)] && $tkstate(safe)} {
            return -code error "resetting the user inactivity timer is not allowed in a safe interpreter"
        }
        ::ztk::priv::display inactive reset
        return
    }
    # A safe interpreter does not learn the time of the input, as in Tk.
    variable tkstate
    if {[info exists tkstate(safe)] && $tkstate(safe)} {return -1}
    ::ztk::priv::display inactive
}

proc ::ztk::priv::tk_useinputmethods {args} {
    variable tkstate
    set args [tk_displayof {*}$args]
    if {[llength $args] > 1} {
        return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"tk useinputmethods ?-displayof window? ?boolean?\""
    }
    if {[llength $args] == 1} {
        set b [lindex $args 0]
        # Tcl_GetBooleanFromObj takes a number too: 0 is false.
        if {![string is boolean -strict $b] && ![string is double -strict $b]} { return -code error -errorcode {TCL VALUE NUMBER} "expected boolean value but got \"$b\"" }
        set tkstate(useinputmethods) [expr {!!$b}]
    }
    # Windows and macOS have no X input methods: Tk gives 0 there (tk-4.7).
    if {[tk windowingsystem] ne "x11"} { return 0 }
    return $tkstate(useinputmethods)
}

proc ::ztk::priv::tk_caret {args} {
    variable caret
    set usage "wrong # args: should be \"tk caret window ?-x x? ?-y y? ?-height height?\""
    if {[llength $args] == 0} { return -code error -errorcode {TCL WRONGARGS} $usage }
    set w [lindex $args 0]
    if {![winfo exists $w]} {return -code error -errorcode [list TK LOOKUP WINDOW $w] "bad window path name \"$w\""}
    if {![info exists caret($w)]} {set caret($w) {-height 0 -x 0 -y 0}}
    set args [lrange $args 1 end]
    if {[llength $args] == 0} {return $caret($w)}
    set opts {}
    foreach {k -} $args {
        set full [lsearch -inline -all -glob {-x -y -height} $k*]
        if {[llength $full] != 1} {
            return -code error "bad caret option \"$k\": must be -x, -y, or -height"
        }
    }
    # One option: its value.
    if {[llength $args] == 1} {
        return [dict get $caret($w) [lsearch -inline -glob {-x -y -height} [lindex $args 0]*]]
    }
    if {[llength $args] % 2} { return -code error -errorcode {TCL WRONGARGS} $usage }
    foreach {k v} $args { lappend opts [lsearch -inline -glob {-x -y -height} $k*] $v }
    foreach {k v} $opts {
        if {![string is integer -strict $v]} {
            if {[catch {winfo pixels $w $v} px]} { return -code error $px }
            set v $px
        }
        dict set caret($w) $k $v
    }
    return
}

# `tk busy`: the window keeps a busy mark that `status` and `current`
# give. The cover, its class Busy, and the order of the errors follow
# tkBusy.c, Tk_BusyObjCmd, core-8-6-16. In Tcl 9 mode, the texts, the
# result of hold, and the subcommand busywindow follow core-9-1-0.
# ztk does not block the input of a busy window.
proc ::ztk::priv::tk_busy {args} {
    variable busy
    set tk9 [string match 9.* [info tclversion]]
    if {![llength $args]} {
        if {$tk9} {return -code error -errorcode {TCL WRONGARGS} {wrong # args: should be "tk busy options ?arg ...?"}}
        return -code error -errorcode {TCL WRONGARGS} {wrong # args: should be "tk busy options ?arg arg ...?"}
    }
    BusyPrune
    set sub [lindex $args 0]
    # `tk busy WINDOW ?option value ...?` is `tk busy hold`.
    if {[string index $sub 0] eq "."} {
        if {$tk9 && [llength $args] % 2 == 0} {
            return -code error {wrong # args: should be "tk busy window ?-option value ...?"}
        }
        set args [linsert $args 0 hold]
        set sub hold
    }
    set subs {cget configure current forget hold status}
    if {$tk9} {set subs [linsert $subs 0 busywindow]}
    set m [lsearch -all -inline -glob $subs $sub*]
    if {$sub in $subs} {set m [list $sub]}
    if {[llength $m] != 1} {
        set last [lindex $subs end]
        # Tcl_GetIndexFromObj calls a prefix of more than one name ambiguous.
        set what [expr {[llength $m] > 1 ? "ambiguous" : "bad"}]
        return -code error -errorcode [list TCL LOOKUP INDEX option $sub] "$what option \"$sub\": must be [join [lrange $subs 0 end-1] {, }], or $last"
    }
    set sub [lindex $m 0]
    set rest [lrange $args 1 end]
    set w [lindex $rest 0]
    switch -- $sub {
        busywindow {
            if {[llength $rest] != 1} {
                return -code error {wrong # args: should be "tk busy busywindow window"}
            }
            # A window that is not busy, or no window, gives "".
            if {![winfo exists $w] || ![dict exists $busy $w]} {return}
            return [BusyName $w]
        }
        hold {
            if {$tk9 && ([llength $rest] == 0 || [llength $rest] % 2 == 0)} {
                return -code error {wrong # args: should be "tk busy hold window ?-option value ...?"}
            }
            if {![llength $rest]} {
                return -code error {wrong # args: should be "tk busy hold window ?option value ...?"}
            }
            BusyWindow $w
            if {![dict exists $busy $w]} {
                dict set busy $w [BusyDefault]
                BusyCover $w
            }
            BusyConfigure $w [lrange $rest 1 end]
            if {$tk9} {return [BusyName $w]}
            return
        }
        cget {
            if {[llength $rest] != 2} {
                return -code error {wrong # args: should be "tk busy cget window option"}
            }
            BusyFind $w
            set opt [lindex $rest 1]
            if {$opt ne "-cursor"} {return -code error "unknown option \"$opt\""}
            return [dict get $busy $w]
        }
        configure {
            if {![llength $rest]} {
                if {$tk9} {return -code error {wrong # args: should be "tk busy configure window ?-option value ...?"}}
                return -code error {wrong # args: should be "tk busy configure window ?option? ?value ...?"}
            }
            BusyFind $w
            set opts [lrange $rest 1 end]
            if {[llength $opts] == 0} {
                return [list [list -cursor cursor Cursor [BusyDefault] [dict get $busy $w]]]
            }
            if {[llength $opts] == 1} {
                set opt [lindex $opts 0]
                if {$opt ne "-cursor"} {return -code error "unknown option \"$opt\""}
                return [list -cursor cursor Cursor [BusyDefault] [dict get $busy $w]]
            }
            BusyConfigure $w $opts
            return
        }
        forget {
            if {[llength $rest] != 1} {
                return -code error {wrong # args: should be "tk busy forget window"}
            }
            BusyFind $w
            dict unset busy $w
            catch {destroy [BusyName $w]}
            return
        }
        status {
            if {[llength $rest] != 1} {
                return -code error {wrong # args: should be "tk busy status window"}
            }
            return [dict exists $busy $w]
        }
        current {
            if {[llength $rest] > 1} {
                return -code error {wrong # args: should be "tk busy current ?pattern?"}
            }
            set pat [expr {[llength $rest] ? [lindex $rest 0] : "*"}]
            return [lsearch -all -inline -glob [dict keys $busy] $pat]
        }
    }
}

# The cursor of a busy window with no -cursor: watch, or wait on the
# windowing system win32, as Tk picks it.
proc ::ztk::priv::BusyDefault {} {
    return [expr {[tk windowingsystem] eq "win32" ? "wait" : "watch"}]
}

proc ::ztk::priv::BusyWindow {w} {
    if {![winfo exists $w]} {return -code error -errorcode [list TK LOOKUP WINDOW $w] "bad window path name \"$w\""}
}

proc ::ztk::priv::BusyFind {w} {
    variable busy
    BusyWindow $w
    if {![dict exists $busy $w]} {
        if {[string match 9.* [info tclversion]]} {return -code error "cannot find busy window \"$w\""}
        return -code error "can't find busy window \"$w\""
    }
}

# The cover of a busy window, as Tk names it: a toplevel gets the child
# _Busy, and another window a sibling with _Busy after its name.
proc ::ztk::priv::BusyName {w} {
    if {[winfo toplevel $w] eq $w} {
        return [expr {$w eq "." ? "._Busy" : "$w._Busy"}]
    }
    return ${w}_Busy
}

# Makes the cover: a frame of the class Busy with no background over
# the window, so a click on the window goes to the cover.
proc ::ztk::priv::BusyCover {w} {
    set c [BusyName $w]
    catch {destroy $c}
    frame $c -class Busy -background {} -borderwidth 0 -highlightthickness 0
    if {[winfo toplevel $w] eq $w} {
        place $c -x 0 -y 0 -relwidth 1 -relheight 1
    } else {
        place $c -in $w -x 0 -y 0 -relwidth 1 -relheight 1
    }
    raise $c
}

# Sets the options of a busy window. Only -cursor exists. A bad cursor
# leaves the window busy, as in Tk.
proc ::ztk::priv::BusyConfigure {w opts} {
    variable busy
    foreach {k v} $opts {
        if {$k ne "-cursor"} {return -code error "unknown option \"$k\""}
    }
    if {[llength $opts] % 2} {return -code error "value for \"[lindex $opts end]\" missing"}
    set c [BusyName $w]
    foreach {k v} $opts {
        if {[winfo exists $c]} {
            $c configure -cursor $v
        } else {
            set old [$w cget -cursor]
            $w configure -cursor $v
            $w configure -cursor $old
        }
        dict set busy $w $v
    }
    if {[winfo exists $c]} {$c configure -cursor [dict get $busy $w]}
}

# Drops each busy window that no longer exists, with its cover.
proc ::ztk::priv::BusyPrune {} {
    variable busy
    dict for {w c} $busy {
        if {![winfo exists $w]} {
            dict unset busy $w
            catch {destroy [BusyName $w]}
        }
    }
}

# `tk fontchooser`: the options are stored, and `show` and `hide` set
# -visible and send <<TkFontchooserVisibility>>. With the font dialog of
# a backend (`::ztk::priv::nativefont`), `show` runs the dialog to its
# end, as the font dialog of Tk on Windows does. A chosen font goes in
# -font and at the end of the words of -command, and the parent gets
# <<TkFontchooserFontChanged>>. With the font panel of a backend that
# stays open (`::ztk::priv::fontpanel`, macOS), `show` returns at once, as
# in Tk on macOS: each choice in the panel sets -font, calls -command,
# and sends <<TkFontchooserFontChanged>>, and a change of -font or
# -title goes to the open panel. With no font dialog, `show` shows the
# dialog that ztk draws (::ztk::dialog::FontShow of dialogs.tcl).
proc ::ztk::priv::tk_fontargs {} {
    variable fontchooser
    set f $fontchooser(-font)
    if {$f eq "" || [catch {font actual $f} a]} {set a [font actual TkDefaultFont]}
    set size [dict get $a -size]
    # A size below 0 is in pixels.
    if {$size < 0} {set size [expr {round(-$size * 72.0 / [winfo fpixels . 1i])}]}
    list [dict get $a -family] $size [expr {[dict get $a -weight] eq "bold"}] \
        [expr {[dict get $a -slant] eq "italic"}] [dict get $a -underline] [dict get $a -overstrike]
}

proc ::ztk::priv::tk_fontpanelshow {} {
    variable fontchooser
    ::ztk::priv::fontpanel show $fontchooser(-title) {*}[::ztk::priv::tk_fontargs] $fontchooser(-parent)
}

# An event of the font panel: `changed FONT` or `closed`.
proc ::ztk::priv::tk_fontpanel {what {font ""}} {
    variable fontchooser
    set parent $fontchooser(-parent)
    if {$what eq "closed"} {
        if {!$fontchooser(-visible)} return
        set fontchooser(-visible) 0
        catch {event generate $parent <<TkFontchooserVisibility>>}
        return
    }
    set fontchooser(-font) $font
    if {$fontchooser(-command) ne ""} {uplevel #0 [linsert $fontchooser(-command) end $font]}
    catch {event generate $parent <<TkFontchooserFontChanged>>}
}

proc ::ztk::priv::tk_fontshow {} {
    variable fontchooser
    if {[info commands ::ztk::priv::fontpanel] ne ""} {
        ::ztk::priv::tk_fontpanelshow
        if {!$fontchooser(-visible)} {
            set fontchooser(-visible) 1
            catch {event generate $fontchooser(-parent) <<TkFontchooserVisibility>>}
        }
        return
    }
    lassign [::ztk::priv::tk_fontargs] family size bold italic underline overstrike
    set parent $fontchooser(-parent)
    set fontchooser(-visible) 1
    catch {event generate $parent <<TkFontchooserVisibility>>}
    set code [catch {::ztk::priv::nativefont $fontchooser(-title) $family $size \
        $bold $italic $underline $overstrike $parent} got opts]
    set fontchooser(-visible) 0
    catch {event generate $parent <<TkFontchooserVisibility>>}
    if {$code} {return -options $opts $got}
    if {$got eq ""} return
    set fontchooser(-font) $got
    if {$fontchooser(-command) ne ""} {uplevel #0 [linsert $fontchooser(-command) end $got]}
    catch {event generate $parent <<TkFontchooserFontChanged>>}
    return
}

proc ::ztk::priv::tk_fontchooser {{sub ""} args} {
    variable fontchooser
    switch -- $sub {
        configure {
            # As FontchooserConfigureCmd of Tk's macosx/tkMacOSXDialog.c:
            # all the options in a dict, the value of one option, or the
            # pairs to set, each checked before it is set.
            set names {-parent -title -font -command -visible}
            if {[llength $args] == 0} {
                set d {}
                foreach k $names {dict set d $k $fontchooser($k)}
                return $d
            }
            for {set i 0} {$i < [llength $args]} {incr i 2} {
                set k [tcl::prefix match -message option $names [lindex $args $i]]
                if {[llength $args] == 1} {return $fontchooser($k)}
                if {$i + 1 == [llength $args]} {
                    return -code error -errorcode {TK FONTDIALOG VALUE} "value for \"[lindex $args $i]\" missing"
                }
                set v [lindex $args $i+1]
                switch -- $k {
                    -visible {
                        return -code error -errorcode {TK FONTDIALOG READONLY} "cannot change read-only option \"-visible\": use the show or hide command"
                    }
                    -parent {
                        if {![winfo exists $v]} {
                            return -code error -errorcode [list TK LOOKUP WINDOW $v] "bad window path name \"$v\""
                        }
                    }
                }
                set fontchooser($k) $v
            }
            if {$fontchooser(-visible) && [info commands ::ztk::priv::fontpanel] ne ""} {
                ::ztk::priv::tk_fontpanelshow
            }
            return
        }
        show - hide {
            if {$sub eq "show" && ([info commands ::ztk::priv::nativefont] ne ""
                    || [info commands ::ztk::priv::fontpanel] ne "")} {
                return [::ztk::priv::tk_fontshow]
            }
            if {$sub eq "hide" && [info commands ::ztk::priv::fontpanel] ne ""} {
                ::ztk::priv::fontpanel hide
                if {$fontchooser(-visible)} {
                    set fontchooser(-visible) 0
                    catch {event generate $fontchooser(-parent) <<TkFontchooserVisibility>>}
                }
                return
            }
            # The dialog that ztk draws (dialogs.tcl).
            if {[info commands ::ztk::priv::nativefont] eq "" && [info commands ::ztk::priv::fontpanel] eq ""} {
                if {$sub eq "show"} {return [::ztk::dialog::FontShow]}
                return [::ztk::dialog::FontHide]
            }
            set fontchooser(-visible) [expr {$sub eq "show"}]
            catch {event generate $fontchooser(-parent) <<TkFontchooserVisibility>>}
            return
        }
        default {
            return -code error "unknown or ambiguous subcommand \"$sub\": must be configure, hide, or show"
        }
    }
}

# The names of the themes of ttk, and the command that selects one.
proc ::ttk::themes {{all 0}} {
    return [::ttk::style theme names]
}

# ttk::setTheme records the theme in ::ttk::currentTheme, as ttk.tcl of
# Tk does: the theme_use of Python's tkinter reads it (ztk#885).
proc ::ttk::setTheme {theme} {
    ::ttk::style theme use $theme
    set ::ttk::currentTheme $theme
}
namespace eval ::ttk {
    variable currentTheme [::ttk::style theme use]
}

# The bytes of a file, for `image create photo -file`.
# The bytes of the file of `option readfile`. A read error names the
# file, not the channel, as in wish.
# The magnifier of a finger (src/lens.zig): puts the insertion cursor of
# an entry, a spinbox, a combobox, or a text at the point x y of the
# widget, with the focus, and no selection.
proc ::ztk::priv::lensTo {w x y} {
    if {[winfo class $w] eq "Text"} {
        $w tag remove sel 1.0 end
        $w mark set insert @$x,$y
        $w see insert
    } else {
        $w selection clear
        $w icursor @$x
    }
    focus $w
}

# The height of the line of the insertion cursor of an entry or a text,
# in pixels, or 0 out of view.
proc ::ztk::priv::lensLine {w} {
    set b [$w bbox insert]
    if {$b eq ""} {return 0}
    return [lindex $b 3]
}

# The ends of the selection of an entry or a text in the widget: x, top
# y, and height of the start, then of the end. Empty with no selection.
# An end out of view gives -1 -1 0.
proc ::ztk::priv::selEnds {w} {
    if {[winfo class $w] eq "Text"} {
        if {[$w tag ranges sel] eq ""} {return {}}
        set a [$w bbox sel.first]
        set b [$w bbox "sel.last - 1 char"]
        set r {}
        if {$a eq ""} {lappend r -1 -1 0} else {lappend r [lindex $a 0] [lindex $a 1] [lindex $a 3]}
        if {$b eq ""} {lappend r -1 -1 0} else {
            lappend r [expr {[lindex $b 0] + [lindex $b 2]}] [lindex $b 1] [lindex $b 3]
        }
        return $r
    }
    if {![$w selection present]} {return {}}
    set a [$w bbox [$w index sel.first]]
    set b [$w bbox [expr {[$w index sel.last] - 1}]]
    return [list [lindex $a 0] [lindex $a 1] [lindex $a 3] \
        [expr {[lindex $b 0] + [lindex $b 2]}] [lindex $b 1] [lindex $b 3]]
}

# Moves one end of the selection to the point x y of the widget: the
# start for which 0, the end for 1. The other end stays.
proc ::ztk::priv::lensHandle {w which x y} {
    if {[winfo class $w] eq "Text"} {
        if {[$w tag ranges sel] eq ""} return
        set other [$w index [expr {$which ? "sel.first" : "sel.last"}]]
        set new [$w index @$x,$y]
        if {$which && [$w compare $new <= $other]} {set new [$w index "$other + 1 char"]}
        if {!$which && [$w compare $new >= $other]} {set new [$w index "$other - 1 char"]}
        $w tag remove sel 1.0 end
        if {$which} {$w tag add sel $other $new} else {$w tag add sel $new $other}
        $w mark set insert $new
        $w see $new
        return
    }
    if {![$w selection present]} return
    set other [$w index [expr {$which ? "sel.first" : "sel.last"}]]
    set new [$w index @$x]
    if {$which && $new <= $other} {set new [expr {$other + 1}]}
    if {!$which && $new >= $other} {set new [expr {$other - 1}]}
    if {$which} {$w selection range $other $new} else {$w selection range $new $other}
    $w icursor $new
}

proc ::ztk::priv::readoptionfile {path} {
    set f [open $path rb]
    try {
        return [read $f]
    } trap POSIX {msg opts} {
        regsub {^error reading "[^"]*": } $msg {} why
        return -code error -errorcode [dict get $opts -errorcode] "error reading file \"$path\": $why"
    } finally {
        close $f
    }
}

proc ::ztk::priv::readbinary {path} {
    set f [open $path rb]
    try {
        return [read $f]
    } finally {
        close $f
    }
}

# Writes bytes to a new file, for `PHOTO write`.
proc ::ztk::priv::writebinary {path data} {
    set f [open $path wb]
    try {
        puts -nonewline $f $data
    } finally {
        close $f
    }
}

# send ?-async? ?-displayof window? ?--? interpName arg ?arg ...?: runs
# a script in the application with that name. The one application that
# ztk reaches is the application of the caller, so the script runs at
# the global level of this interpreter, and each other name gives the
# message of wish for an application that is not on the display. An
# option can have a short form of two or more characters, as in wish.
proc ::ztk::priv::sendImpl {args} {
    set async 0
    set n [llength $args]
    set i 0
    # The last word is never an option, as in Tk_SendCmd.
    while {$i < $n - 1} {
        set a [lindex $args $i]
        set len [string length $a]
        if {$a eq "--"} {
            incr i
            break
        } elseif {$len >= 2 && [string equal -length $len $a -async]} {
            set async 1
            incr i
        } elseif {$len >= 2 && [string equal -length $len $a -displayof] && $i + 1 < $n} {
            set w [lindex $args $i+1]
            if {![winfo exists $w]} {
                return -code error -errorcode [list TK LOOKUP WINDOW $w] \
                    "bad window path name \"$w\""
            }
            incr i 2
        } elseif {[string index $a 0] eq "-" && [string match 9.* [info tclversion]]} {
            # Tk 9: another word with a "-" is a bad option (Tk_SendCmd).
            # Tk 8.6 takes it as the name of the application.
            return -code error -errorcode [list TCL LOOKUP INDEX option $a] \
                "bad option \"$a\": must be -async, -displayof, or --"
        } else {
            break
        }
    }
    if {$n - $i < 2} {
        return -code error -errorcode {TCL WRONGARGS} \
            "wrong # args: should be \"send ?-option value ...? interpName arg ?arg ...?\""
    }
    set name [lindex $args $i]
    if {$name ne [tk appname] && [::ztk::priv::display on]} {
        set r [::ztk::priv::display send $name [concat {*}[lrange $args $i+1 end]] [expr {!$async}]]
        if {[llength $r] == 0} {
            return -code error -errorcode [list TK LOOKUP APPLICATION $name] \
                "no application named \"$name\""
        }
        lassign $r code value info ecode
        if {$code} {return -code error -errorinfo $info -errorcode $ecode $value}
        return $value
    }
    if {$name ne [tk appname]} {
        return -code error -errorcode [list TK LOOKUP APPLICATION $name] \
            "no application named \"$name\""
    }
    set code [catch {uplevel #0 [concat {*}[lrange $args $i+1 end]]} result opts]
    if {$code == 1} {
        return -code error -errorinfo [::ztk::priv::sendInfo [dict get $opts -errorinfo]] \
            -errorcode [dict get $opts -errorcode] $result
    }
    dict incr opts -level
    return -options $opts $result
}

# The error info of a script that `send` runs, with no line of the
# `uplevel` that runs it, as Tk gives it.
proc ::ztk::priv::sendInfo {info} {
    set i [string last "\n    (\"uplevel\" body line" $info]
    if {$i < 0} {return $info}
    return [string range $info 0 $i-1]
}

# The command `send`. On a shared display its delete removes the app from
# the display, and `tk appname NAME` makes it again, as in Tk. An app with
# no shared display puts no trace on it: a command trace stops the compact
# of the arena.
proc ::ztk::priv::sendDefine {} {
    proc ::send {args} [info body ::ztk::priv::sendImpl]
}
proc ::ztk::priv::sendTrace {} {
    if {![::ztk::priv::display on]} return
    if {"::ztk::priv::sendGone" in [join [trace info command ::send]]} return
    trace add command ::send delete ::ztk::priv::sendGone
}
proc ::ztk::priv::sendGone {args} {
    if {[::ztk::priv::display on]} {::ztk::priv::display unregister}
}
::ztk::priv::sendDefine

# tk_optionMenu pathName varName value ?value ...?: a menubutton that
# shows the global variable, and a menu with a radio entry for each
# value. Gives the name of the menu.
proc ::tk_optionMenu {w varName first args} {
    upvar #0 $varName var
    if {![info exists var]} {set var $first}
    menubutton $w -textvariable $varName -indicatoron 1 -menu $w.menu \
        -relief raised -anchor c -direction flush
    menu $w.menu -tearoff 0
    foreach v [linsert $args 0 $first] {
        $w.menu add radiobutton -label $v -variable $varName -value $v
    }
    return $w.menu
}

# The folder of the Tk library. ztk has no files of the Tk library, so
# the variable is empty, as an app that only reads it expects.
if {![info exists ::tk_library]} {set ::tk_library ""}

# The order of the keyboard traversal, from the manual page focusNext.n:
# the widgets of a toplevel in depth-first order, the children of a
# widget in their stacking order, with no widget of another toplevel.
# Each command gives the next or the previous widget that can take the
# focus, or the window itself when no other can.
proc ::tk_focusNext {w} {
    set cur $w
    while 1 {
        # The first child that is not a toplevel, else the next sibling of
        # the widget or of an ancestor.
        set next ""
        foreach c [winfo children $cur] {
            if {[winfo toplevel $c] ne $c} {set next $c; break}
        }
        while {$next eq ""} {
            if {[winfo toplevel $cur] eq $cur} {set next $cur; break}
            set parent [winfo parent $cur]
            set sibs [winfo children $parent]
            set i [lsearch -exact $sibs $cur]
            foreach c [lrange $sibs [expr {$i + 1}] end] {
                if {[winfo toplevel $c] ne $c} {set next $c; break}
            }
            if {$next eq ""} {set cur $parent}
        }
        set cur $next
        if {$cur eq $w || [::tk::FocusOK $cur]} {return $cur}
    }
}

proc ::tk_focusPrev {w} {
    set cur $w
    while 1 {
        if {[winfo toplevel $cur] eq $cur} {
            set prev $cur
        } else {
            set parent [winfo parent $cur]
            set sibs [winfo children $parent]
            set i [lsearch -exact $sibs $cur]
            set prev $parent
            for {set k [expr {$i - 1}]} {$k >= 0} {incr k -1} {
                set c [lindex $sibs $k]
                if {[winfo toplevel $c] ne $c} {set prev $c; break}
            }
            if {$prev eq $parent} {
                set cur $prev
                if {$cur eq $w || [::tk::FocusOK $cur]} {return $cur}
                continue
            }
        }
        # The last descendant of the previous sibling, or of the toplevel.
        set cur $prev
        while 1 {
            set last ""
            foreach c [winfo children $cur] {
                if {[winfo toplevel $c] ne $c} {set last $c}
            }
            if {$last eq ""} break
            set cur $last
        }
        if {$cur eq $w || [::tk::FocusOK $cur]} {return $cur}
    }
}

# 1 when the keyboard traversal can stop at a widget: its -takefocus,
# or else a widget that is viewable, not disabled, and takes keys.
proc ::tk::FocusOK {w} {
    if {![catch {$w cget -takefocus} value] && $value ni {"" 0 1}} {
        # The answer of a script decides, also for a window that is not
        # mapped.
        set value [uplevel #0 $value [list $w]]
        if {$value ne ""} {return [expr {!!$value}]}
    }
    return [::ztk::priv::focus_ok $w]
}

if {![info exists ::tcl_interactive]} {set ::tcl_interactive 0}

# The selection command of Tk, inside the app: `own` and `clear` keep the
# owner of each selection, `handle` keeps the handlers, and `get` calls
# the handler of the owner. With no owner, the selection CLIPBOARD gives
# the text of the clipboard.
namespace eval ::ztk::priv::sel {
    variable owner
    variable lost
    variable handler
    variable oserial
    variable hserial
    array set owner {}
    array set lost {}
    array set handler {}
    array set oserial {}
    array set hserial {}
}

# The options of a subcommand: each word that starts with "-" is an
# option, a unique prefix of one of NAMES, with the next word as its
# value. The words after the options stay in the variable ARGSVAR.
proc ::ztk::priv::sel::Opts {argsVar names} {
    upvar 1 $argsVar a
    set opts [dict create -selection PRIMARY -type {} -displayof . -format STRING -command {}]
    while {[llength $a] > 0 && [string index [lindex $a 0] 0] eq "-"} {
        set k [lindex $a 0]
        set full [lsearch -all -inline -glob $names [string map {* \\* ? \\? [ \\[ \\ \\\\} $k]*]
        if {[llength $full] != 1} {
            if {[llength $names] == 2} {
                set must [join $names " or "]
            } else {
                set must "[join [lrange $names 0 end-1] {, }], or [lindex $names end]"
            }
            return -code error -errorcode [list TCL LOOKUP INDEX option $k] "bad option \"$k\": must be $must"
        }
        if {[llength $a] < 2} {
            return -code error -errorcode {TK SELECTION VALUE} "value for \"$k\" missing"
        }
        dict set opts [lindex $full 0] [lindex $a 1]
        set a [lrange $a 2 end]
    }
    return $opts
}

# An error unless W is a window.
proc ::ztk::priv::sel::Window {w} {
    if {![winfo exists $w]} {
        return -code error -errorcode [list TK LOOKUP WINDOW $w] "bad window path name \"$w\""
    }
}

# The owner of the selection S, or "" when it has none.
proc ::ztk::priv::sel::Owner {s} {
    variable owner
    variable oserial
    if {![info exists owner($s)]} {return ""}
    set w $owner($s)
    if {[info exists oserial($s)] && [serial $w] != $oserial($s)} {
        unset owner($s)
        return ""
    }
    if {![winfo exists $w]} {return ""}
    return $w
}

# The command of the handler KEY, or "" when it has none or its window
# was destroyed.
proc ::ztk::priv::sel::Handler {key} {
    variable handler
    variable hserial
    if {![info exists handler($key)]} {return ""}
    if {[serial [lindex $key 0]] != $hserial($key)} {
        unset handler($key) hserial($key)
        return ""
    }
    return $handler($key)
}

# The types that the owner W of the selection S gives: the types of its
# handlers, UTF8_STRING with STRING (Tk on Windows has no UTF8_STRING),
# and the types of Tk.
proc ::ztk::priv::sel::Targets {w s} {
    variable handler
    set out {MULTIPLE TARGETS TIMESTAMP TK_APPLICATION TK_WINDOW}
    set utf8 [expr {[tk windowingsystem] ne "win32"}]
    foreach key [lsort [array names handler]] {
        lassign $key hw hs ht
        if {$hw ne $w || $hs ne $s || [Handler $key] eq ""} continue
        if {$ht ni $out} {lappend out $ht}
        if {$utf8 && $ht eq "STRING" && "UTF8_STRING" ni $out} {lappend out UTF8_STRING}
    }
    return $out
}

# The value of the type T of the selection S from its owner W, in parts
# of 4000 characters at most, as Tk asks the handler. It is an error when
# the handler fails or destroys the owner.
proc ::ztk::priv::sel::Fetch {w s t} {
    variable handler
    set fail "$s selection doesn't exist or form \"$t\" not defined"
    set key [list $w $s $t]
    # A handler of the script comes before the types of Tk.
    if {[Handler $key] eq ""} {
        switch -- $t {
            TARGETS {return [Targets $w $s]}
            TIMESTAMP {return 0x0}
            TK_APPLICATION {return [tk appname]}
            TK_WINDOW {return $w}
        }
    }
    if {[Handler $key] eq "" && $t eq "UTF8_STRING"} {
        set key [list $w $s STRING]
    }
    if {[Handler $key] eq ""} {
        return -code error $fail
    }
    set out ""
    set offset 0
    while 1 {
        set cmd [Handler $key]
        if {$cmd eq ""} {
            return -code error $fail
        }
        # An error of the handler is a background error too, as in Tk.
        if {[catch {uplevel #0 $cmd [list $offset 4000]} part]} {
            after idle [list return -code error $part]
            return -code error $fail
        }
        # The handler can destroy the owner. A clear of the selection
        # lets the get go on.
        if {![winfo exists $w]} {
            return -code error $fail
        }
        set part [string range $part 0 3999]
        append out $part
        if {[string length $part] < 4000} break
        incr offset 4000
    }
    return $out
}

# The value of the type T of the selection S from its owner W for
# another app of a shared display, as the X11 Tk gives it. A value of
# 4000 characters or more goes in parts: the handler runs once over the
# whole value to measure it, and once more to send it. A handler that
# goes away or that makes the send take more than the 5 seconds of the
# requester gives "selection owner didn't respond". A handler with a
# format other than a text gives a list of 32-bit numbers in hex.
proc ::ztk::priv::sel::Remote {w s t} {
    variable hformat
    set fail "$s selection doesn't exist or form \"$t\" not defined"
    set key [list $w $s $t]
    if {[Handler $key] eq ""} {
        switch -- $t {
            TIMESTAMP {return [Hex 0]}
            TARGETS - TK_APPLICATION - TK_WINDOW {return [Fetch $w $s $t]}
            UTF8_STRING {set key [list $w $s STRING]}
        }
    }
    set start [clock milliseconds]
    # The first pass measures the value. A value of more than one part
    # goes again from the start, as the send of an INCR transfer.
    set out [Chunks $key $w $fail 0 calls]
    if {$calls > 1} {
        set out [Chunks $key $w $fail [expr {$t in {STRING TEXT COMPOUND_TEXT}}] calls $start]
    }
    if {[info exists hformat($key)] && $hformat($key) ni {STRING UTF8_STRING TEXT COMPOUND_TEXT ATOM}} {
        return [Hex {*}[regexp -all -inline {\S+} $out]]
    }
    # The type STRING is Latin-1: each other character is "?".
    if {$t eq "STRING"} {regsub -all {[^\u0000-\u00ff]} $out ? out}
    return $out
}

# The value of the handler KEY of the owner W in parts of 4000 bytes of
# UTF-8, as HandleTclCommand of generic/tkSelect.c (Tk core-8-6-16) asks
# for them: the handler gets an offset in characters and a count of
# bytes. A character that the end of a part cuts goes at the start of
# the next part, and the count of that part is less by its bytes. With
# CONVERT, the bytes of a cut character at the end of the value so far
# wait for the next part too, as the conversion to the type of X11 holds
# them, and the count is less by them as well. The part that is shorter
# than its count is the last. CALLS gets the number of calls. With
# START, a send that takes more than 5 seconds fails.
proc ::ztk::priv::sel::Chunks {key w fail convert callsVar {start ""}} {
    upvar 1 $callsVar calls
    set calls 0
    set char 0
    set carry ""
    set held 0
    set out ""
    while 1 {
        set ask [expr {4000 - $held}]
        set max [expr {$ask - [string length $carry]}]
        incr calls
        if {$start eq ""} {
            set part [Part $key $w $char $max $fail]
        } elseif {[catch {Part $key $w $char $max $fail} part] || [clock milliseconds] - $start > 5000} {
            return -code error -errorcode {TK SELECTION TIMEOUT} "selection owner didn't respond"
        }
        set bytes [encoding convertto utf-8 $part]
        set n [string length $bytes]
        if {$n <= $max} {
            set chunk $carry$bytes
            incr char [string length $part]
            set carry ""
        } else {
            set chunk $carry[string range $bytes 0 $max-1]
            # Each character that starts before the cut counts.
            set pos 0
            foreach c [split $part ""] {
                if {$pos >= $max} break
                incr pos [string length [encoding convertto utf-8 $c]]
                incr char
            }
            set carry [string range $bytes $max $pos-1]
        }
        append out $chunk
        if {$convert} {set held [Cut $out]}
        if {[string length $chunk] < $ask} break
    }
    return [encoding convertfrom utf-8 $out]
}

# The number of bytes at the end of the UTF-8 BYTES that start a
# character and do not end it.
proc ::ztk::priv::sel::Cut {bytes} {
    set n [string length $bytes]
    for {set k 1} {$k <= 3 && $k <= $n} {incr k} {
        binary scan [string index $bytes end-[expr {$k - 1}]] cu b
        if {($b & 0xc0) == 0x80} continue
        set need [expr {$b >= 0xf0 ? 4 : $b >= 0xe0 ? 3 : $b >= 0xc0 ? 2 : 1}]
        return [expr {$need > $k ? $k : 0}]
    }
    return 0
}

# The part at OFFSET of at most MAX of the handler KEY of the owner W,
# for Remote: an error with the message FAIL when the handler fails,
# destroys W, or removes itself.
proc ::ztk::priv::sel::Part {key w offset max fail} {
    set cmd [Handler $key]
    if {$cmd eq ""} {return -code error $fail}
    # An error of the handler is a background error too, as in Tk.
    if {[catch {uplevel #0 $cmd [list $offset $max]} part]} {
        after idle [list return -code error $part]
        return -code error $fail
    }
    if {![winfo exists $w] || [Handler $key] eq ""} {return -code error $fail}
    return $part
}

# The words as the 32-bit numbers of the X11 Tk, each in hex and with a
# space after it. A word that is not an integer is 0.
proc ::ztk::priv::sel::Hex {args} {
    if {[llength $args] == 0} {return " "}
    set out ""
    foreach x $args {
        if {![string is entier -strict $x]} {set x 0}
        append out [format "0x%x " [expr {$x & 0xffffffff}]]
    }
    return $out
}

# The PRIMARY selection of an entry, a spinbox, or a ttk::entry with
# -exportselection (exportSel of src/widgets/entry.zig): the selected
# text, with the show character for each character of a hidden text.
proc ::ztk::priv::sel::entryFetch {w offset max} {
    if {![winfo exists $w] || ![$w cget -exportselection] || ![$w selection present]} {
        return -code error "PRIMARY selection doesn't exist or form \"STRING\" not defined"
    }
    set s [string range [$w get] [$w index sel.first] [$w index sel.last]-1]
    if {![catch {$w cget -show} show] && $show ne ""} {
        set s [string repeat [string index $show 0] [string length $s]]
    }
    return [string range $s $offset [expr {$offset + $max - 1}]]
}

# The loss of PRIMARY clears the selection of the entry, as in Tk.
proc ::ztk::priv::sel::canvasFetch {w offset max} {
    if {![winfo exists $w] || [set id [$w select item]] eq ""} {
        return -code error "PRIMARY selection doesn't exist or form \"STRING\" not defined"
    }
    set s [string range [$w itemcget $id -text] [$w index $id sel.first] [$w index $id sel.last]]
    return [string range $s $offset [expr {$offset + $max - 1}]]
}

proc ::ztk::priv::sel::canvasLost {w} {
    if {[winfo exists $w]} {$w select clear}
}

# The text of the ranges of sel of a text, as the handler of PRIMARY.
proc ::ztk::priv::sel::textFetch {w offset max} {
    if {![winfo exists $w] || ![$w cget -exportselection] || [set r [$w tag ranges sel]] eq ""} {
        return -code error "PRIMARY selection doesn't exist or form \"STRING\" not defined"
    }
    set s ""
    foreach {a b} $r {append s [$w get $a $b]}
    return [string range $s $offset [expr {$offset + $max - 1}]]
}

# The loss of PRIMARY removes sel of the text, as in Tk on X11. On
# macOS and Windows the text keeps sel (text-21.2 of Tk, ztk#1851). A
# text with an empty sel gets <<Selection>> too, as in Tk (ztk#2503).
proc ::ztk::priv::sel::textLost {w} {
    if {[tk windowingsystem] in {aqua win32}} return
    if {![winfo exists $w] || ![$w cget -exportselection]} return
    if {[$w tag ranges sel] eq ""} {
        after idle [list ::ztk::priv::sel::textEvent $w]
    } else {
        $w tag remove sel 1.0 end
    }
}

proc ::ztk::priv::sel::textEvent {w} {
    if {[winfo exists $w]} {event generate $w <<Selection>>}
}

# The PRIMARY selection of a listbox with -exportselection: the selected
# rows, one for each line.
proc ::ztk::priv::sel::listboxFetch {w offset max} {
    set rows {}
    if {[winfo exists $w] && [$w cget -exportselection]} {
        foreach i [$w curselection] {lappend rows [$w get $i]}
    }
    if {$rows eq ""} {
        return -code error "PRIMARY selection doesn't exist or form \"STRING\" not defined"
    }
    return [string range [join $rows \n] $offset [expr {$offset + $max - 1}]]
}

# The loss of PRIMARY clears the rows and sends <<ListboxSelect>>, as in Tk.
proc ::ztk::priv::sel::listboxLost {w} {
    if {[winfo exists $w] && [$w cget -exportselection] && [$w size] > 0} {
        $w selection clear 0 end
        event generate $w <<ListboxSelect>>
    }
}

# An entry that loses PRIMARY clears its selection on X11. On macOS and
# Windows a classic entry or spinbox of Tk keeps the range, and shows it
# again when it owns the selection again (entry-13.11 of Tk); a ttk entry
# clears it on each platform (entry-4.4 of ttk, ztk#1851).
proc ::ztk::priv::sel::entryLost {w} {
    if {[tk windowingsystem] in {aqua win32} && [winfo exists $w] && [winfo class $w] in {Entry Spinbox}} return
    if {[winfo exists $w] && [$w cget -exportselection]} {$w selection clear}
}

# The answers to the other apps of a shared display (`sharedHost` of
# src/clipboard.zig): {0 VALUE} or {1 MESSAGE INFO CODE}.
namespace eval ::ztk::priv::display {}
proc ::ztk::priv::display::Get {s t} {
    set w [::ztk::priv::sel::Owner $s]
    if {$w eq ""} {return [list 1 "$s selection doesn't exist" {} {TK SELECTION NONE}]}
    if {[catch {::ztk::priv::sel::Remote $w $s $t} r o]} {
        return [list 1 $r [dict get $o -errorinfo] [dict get $o -errorcode]]
    }
    return [list 0 $r]
}
proc ::ztk::priv::display::Lost {s} {
    variable ::ztk::priv::sel::owner
    variable ::ztk::priv::sel::lost
    if {![info exists owner($s)]} {
        # Another app took CLIPBOARD from the clipboard of this one.
        if {$s eq "CLIPBOARD"} {::ztk::priv::sel::clipboardLost}
        return {0 {}}
    }
    unset owner($s)
    if {[info exists lost($s)] && $lost($s) ne ""} {
        set cmd $lost($s)
        unset lost($s)
        catch {uplevel #0 $cmd}
    }
    return {0 {}}
}
proc ::ztk::priv::display::Send {script} {
    if {[catch {uplevel #0 $script} r o]} {
        return [list 1 $r [::ztk::priv::sendInfo [dict get $o -errorinfo]] [dict get $o -errorcode]]
    }
    return [list 0 $r]
}

proc ::selection {args} {
    variable ::ztk::priv::sel::owner
    variable ::ztk::priv::sel::lost
    variable ::ztk::priv::sel::handler
    if {[llength $args] == 0} {
        return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"selection option ?arg ...?\""
    }
    set args [lassign $args sub]
    set full [lsearch -all -inline -glob {clear get handle own} [string map {* \\* ? \\? [ \\[ \\ \\\\} $sub]*]
    if {$sub eq "" || [llength $full] != 1} {
        return -code error -errorcode [list TCL LOOKUP INDEX option $sub] "bad option \"$sub\": must be clear, get, handle, or own"
    }
    switch -- [lindex $full 0] {
        own {
            set o [::ztk::priv::sel::Opts args {-command -displayof -selection}]
            ::ztk::priv::sel::Window [dict get $o -displayof]
            set s [dict get $o -selection]
            if {[llength $args] == 0} {
                return [::ztk::priv::sel::Owner $s]
            }
            if {[llength $args] > 2} {
                return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"selection own ?-option value ...? ?window?\""
            }
            # The old form `selection own window command`.
            if {[llength $args] == 2} {dict set o -command [lindex $args 1]}
            set w [lindex $args 0]
            ::ztk::priv::sel::Window $w
            # The owner gets its window now, as Tk_OwnSelection makes it.
            winfo id $w
            if {[info exists owner($s)] && $owner($s) ne $w && [info exists lost($s)] && $lost($s) ne ""} {
                set cmd $lost($s)
                unset lost($s)
                uplevel #0 $cmd
            }
            # The clipboard loses its data to a window that owns CLIPBOARD.
            if {$s eq "CLIPBOARD"} {::ztk::priv::sel::clipboardLost}
            set owner($s) $w
            set ::ztk::priv::sel::oserial($s) [::ztk::priv::sel::serial $w]
            set lost($s) [dict get $o -command]
            if {[::ztk::priv::display on]} {::ztk::priv::display own $s}
            return
        }
        clear {
            set o [::ztk::priv::sel::Opts args {-displayof -selection}]
            if {[llength $args] > 1} {
                return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"selection clear ?-option value ...?\""
            }
            if {[llength $args] == 1} {dict set o -displayof [lindex $args 0]}
            ::ztk::priv::sel::Window [dict get $o -displayof]
            set s [dict get $o -selection]
            if {[::ztk::priv::display on]} {::ztk::priv::display clear $s}
            if {$s eq "CLIPBOARD" && ![info exists owner($s)]} {::ztk::priv::sel::clipboardLost}
            if {[info exists owner($s)]} {
                unset owner($s)
                if {[info exists lost($s)] && $lost($s) ne ""} {
                    set cmd $lost($s)
                    unset lost($s)
                    uplevel #0 $cmd
                }
            }
            return
        }
        handle {
            set o [::ztk::priv::sel::Opts args {-format -selection -type}]
            if {[llength $args] < 2 || [llength $args] > 4} {
                return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"selection handle ?-option value ...? window command\""
            }
            lassign $args w cmd t f
            ::ztk::priv::sel::Window $w
            if {$t eq ""} {set t [dict get $o -type]}
            if {$t eq ""} {set t STRING}
            if {$f eq ""} {set f [dict get $o -format]}
            set key [list $w [dict get $o -selection] $t]
            if {$cmd eq ""} {
                unset -nocomplain handler($key) ::ztk::priv::sel::hserial($key) ::ztk::priv::sel::hformat($key)
            } else {
                set handler($key) $cmd
                set ::ztk::priv::sel::hserial($key) [::ztk::priv::sel::serial $w]
                set ::ztk::priv::sel::hformat($key) $f
            }
            return
        }
        get {
            set o [::ztk::priv::sel::Opts args {-displayof -selection -type}]
            if {[llength $args] > 1} {
                return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"selection get ?-option value ...?\""
            }
            ::ztk::priv::sel::Window [dict get $o -displayof]
            set s [dict get $o -selection]
            set t [dict get $o -type]
            if {[llength $args] == 1} {set t [lindex $args 0]}
            if {$t eq ""} {set t STRING}
            set w [::ztk::priv::sel::Owner $s]
            if {$w ne ""} {return [::ztk::priv::sel::Fetch $w $s $t]}
            if {[::ztk::priv::display on]} {
                set r [::ztk::priv::display get $s $t]
                if {[llength $r] && [lindex $r 0] == 0} {return [lindex $r 1]}
                if {[lindex $r 1] eq "selection owner didn't respond"} {
                    return -code error -errorcode {TK SELECTION TIMEOUT} [lindex $r 1]
                }
                if {[llength $r]} {
                    return -code error -errorcode {TK SELECTION NONE} "$s selection doesn't exist or form \"$t\" not defined"
                }
            }
            if {$s eq "CLIPBOARD"} {return [clipboard get -type $t]}
            return -code error -errorcode {TK SELECTION NONE} "$s selection doesn't exist or form \"$t\" not defined"
        }
    }
}

# The grid of `wm grid` for a text or a listbox with -setgrid 1: its size
# in characters and lines and the size of one character and one line. An
# empty list when the widget sets no grid. `wm` calls it for the widget
# that holds the grid of a toplevel (gridConfigured in src/wm.zig).
proc ::ztk::priv::wmgrid {w} {
    if {[catch {$w cget -setgrid} g] || !$g} { return {} }
    set f [$w cget -font]
    return [list [$w cget -width] [$w cget -height] [font measure $f 0] [font metrics $f -linespace]]
}

# tk_setPalette and tk_bisque of palette.n. With one argument, the
# argument is the background, and the other colors come from it with the
# rule that the colors of wish 8.6.14 and 9.1.0 follow: the foreground is
# black or white by the sum r + 1.5 g + 0.5 b, the disabled foreground is
# a quarter of the way from the background to the foreground, the trough
# and the selection are 10 percent darker, and the active background is
# 15 percent of each channel lighter, or a third of the way to white when
# that is more. The colors go in ::tk::Palette, in the option database at
# widgetDefault, and in each widget that has the option.
proc ::ztk::priv::palette {given} {
    array set p $given
    if {![info exists p(background)]} {
        return -code error -level 2 "must specify a background color"
    }
    set bg $p(background)
    set back [winfo rgb . $bg]
    lassign $back r g b
    set light [expr {$r + 1.5 * $g + 0.5 * $b > 100000}]
    set nine [expr {[info tclversion] >= 9}]
    if {![info exists p(foreground)]} { set p(foreground) [expr {$light ? "black" : "white"}] }
    set fg $p(foreground)
    set active "#"
    set trough "#"
    set disabled "#"
    foreach c $back f [winfo rgb . $fg] {
        set c8 [expr {$c >> 8}]
        append active [format %02x [expr {min(255, $c8 + max(int(0.15 * $c8), (255 - $c8) / 3))}]]
        append trough [format %02x [expr {int(0.9 * $c) >> 8}]]
        append disabled [format %02x [expr {(3 * $c + $f) / 4 >> 8}]]
    }
    set made [list activeBackground $active activeForeground $fg disabledForeground $disabled \
        highlightBackground $bg highlightColor $fg insertBackground $fg \
        selectBackground $trough selectForeground $fg troughColor $trough]
    if {$nine} { lappend made buttonBackground $bg selectColor [expr {$light ? "white" : "black"}] }
    foreach {name value} $made {
        if {![info exists p($name)]} { set p($name) $value }
    }
    return [array get p]
}

proc ::tk_setPalette {args} {
    if {[llength $args] == 1} { set args [list background [lindex $args 0]] }
    if {[llength $args] % 2} {
        return -code error -errorcode {TCL ARGUMENT FORMAT} "list must have an even number of elements"
    }
    set colors [::ztk::priv::palette $args]
    ::ztk::priv::paletteApply . $colors [expr {[info tclversion] >= 9}]
    foreach {name value} $colors { option add *$name $value widgetDefault }
    array set ::tk::Palette $colors
    return
}

# Tk 9.1 sets each option. Tk 8.6 keeps a color that the script gave: it
# sets an option only when the option still has the value of the option
# database, or its default when the database has none.
proc ::ztk::priv::paletteApply {w colors all} {
    foreach {name value} $colors {
        set opt -[string tolower $name]
        if {[catch {$w configure $opt} conf] || [llength $conf] != 5} { continue }
        lassign $conf - db class default now
        if {!$all && [::ztk::priv::optionset $w $opt]} {
            set old [option get $w $db $class]
            if {$old eq ""} { set old $default }
            if {[catch {expr {[winfo rgb . $old] eq [winfo rgb . $now]}} same] || !$same} { continue }
        }
        catch {$w configure $opt $value}
    }
    foreach c [winfo children $w] { ::ztk::priv::paletteApply $c $colors $all }
}

proc ::tk_bisque {} {
    tk_setPalette activeBackground #e6ceb1 activeForeground black \
        background #ffe4c4 disabledForeground #b0b0b0 foreground black \
        highlightBackground #ffe4c4 highlightColor black \
        insertBackground black selectBackground #e6ceb1 \
        selectForeground black troughColor #cdb79e
}

# ::tk::TraverseToMenu posts the cascade of the menu bar of the
# toplevel of W whose underlined letter is CHAR, as Alt and a letter do.
# An underline outside the label matches no letter. The result is empty.
proc ::tk::TraverseToMenu {w char} {
    if {$char eq "" || ![winfo exists $w]} { return }
    set top [winfo toplevel $w]
    if {[catch {$top cget -menu} bar] || $bar eq "" || ![winfo exists $bar]} { return }
    set last [$bar index end]
    if {$last eq "none" || $last eq ""} { return }
    set char [string tolower $char]
    for {set i 0} {$i <= $last} {incr i} {
        if {[$bar type $i] ne "cascade"} { continue }
        if {[$bar entrycget $i -state] eq "disabled"} { continue }
        set u [$bar entrycget $i -underline]
        set label [$bar entrycget $i -label]
        if {$u < 0 || $u >= [string length $label]} { continue }
        if {[string tolower [string index $label $u]] eq $char} {
            $bar activate $i
            $bar postcascade $i
            return
        }
    }
    return
}

# ::tk::MbPost posts the menu of a menubutton, as a press on it does,
# and ::tk::MenuUnpost unposts a posted menu. Scripts and the tests of
# Tk call them; each gives an empty result.
proc ::tk::MbPost {w {x {}} {y {}}} {
    ::ztk::priv::menubutton press $w
    return
}
proc ::tk::MenuUnpost {menu} {
    if {$menu ne "" && [winfo exists $menu]} {
	$menu unpost
    }
    return
}

# The tearoff of a menu, as library/tearoff.tcl of Tk 8.6.16
# (::tk::TearOffMenu and ::tk::MenuDup): a clone of the menu of the type
# tearoff in a toplevel, with the title of the entry or the menubutton
# that opens the menu.
proc ::tk::TearOffMenu {w {x 0} {y 0}} {

    if {$x == 0} {
	set x [winfo rootx $w]
    }
    if {$y == 0} {
	set y [winfo rooty $w]
	if {[tk windowingsystem] eq "aqua"} {
	    catch {incr y [expr {[$w yposition 1] - 16}]}
	    if {$y < 22} {set y 22}
	}
    }

    # The parent of the copy: the first toplevel above the menu that is
    # not a menu, so that the copy lives as long as that toplevel.
    set parent [winfo parent $w]
    while {[winfo toplevel $parent] ne $parent \
	    || [winfo class $parent] eq "Menu"} {
	set parent [winfo parent $parent]
    }
    if {$parent eq "."} {
	set parent ""
    }
    for {set i 1} 1 {incr i} {
	set menu $parent.tearoff$i
	if {![winfo exists $menu]} {
	    break
	}
    }

    $w clone $menu tearoff


    set parent [winfo parent $w]
    if {[$menu cget -title] ne ""} {
	wm title $menu [$menu cget -title]
    } else {
	switch -- [winfo class $parent] {
	    Menubutton {
		wm title $menu [$parent cget -text]
	    }
	    Menu {
		wm title $menu [$parent entrycget active -label]
	    }
	}
    }

    if {[tk windowingsystem] eq "win32"} {
	set parent [winfo toplevel $parent]
	while {[winfo class $parent] eq "Menu"} {
	    set parent [winfo toplevel [winfo parent $parent]]
	}
	wm transient $menu [winfo toplevel $parent]
	wm attributes $menu -toolwindow 1
    }

    $menu post $x $y

    if {[winfo exists $menu] == 0} {
	return ""
    }


    bind $menu <Enter> {
	set tk::Priv(focus) %W
    }


    set cmd [$w cget -tearoffcommand]
    if {$cmd ne ""} {
	uplevel #0 $cmd [list $w $menu]
    }
    return $menu
}


# A copy of the menu src and its entries with the name dst, with the
# bind tags of src.
proc ::tk::MenuDup {src dst type} {
    set cmd [list menu $dst -type $type]
    foreach option [$src configure] {
	if {[llength $option] == 2} {
	    continue
	}
	if {[lindex $option 0] eq "-type"} {
	    continue
	}
	lappend cmd [lindex $option 0] [lindex $option 4]
    }
    eval $cmd


    set last [$src index last]
    if {$last ne "none"} {
	for {set i [$src cget -tearoff]} {$i <= $last} {incr i} {
	    set cmd [list $dst add [$src type $i]]
	    foreach option [$src entryconfigure $i]  {
		lappend cmd [lindex $option 0] [lindex $option 4]
	    }
	    eval $cmd
	}
    }


    set tags [bindtags $src]
    set x [lsearch -exact $tags $src]
    if {$x >= 0} {lset tags $x $dst}
    bindtags $dst $tags
}

# safe::loadTk, the one way to give a safe child Tk. Its app hides the
# commands that reach the host or the other windows of the process, as
# the Safe Base of Tk does: the list is the one that safe.test of Tk
# 8.6.16 checks. A load of Tk from the safe child itself fails.
# `info loaded` lists Tk as a static package, `{{} Tk}`, in an interpreter
# with Tk, as a wish with a static Tk does. A script finds there the
# command `load {} Tk` that gives Tk to a child.
# ztcl runs `info loaded` itself unless the map of the ensemble names
# another command, so the map points the word at this proc.
proc ::ztk::priv::infoLoaded {args} {
    set list [uplevel 1 [list ::tcl::info::loaded {*}$args]]
    if {[llength $args] > 1} {return $list}
    if {[llength $args] == 1} {
        set i [lindex $args 0]
        if {[catch {interp eval $i {package provide Tk}} v] || $v eq ""} {return $list}
    }
    if {[lsearch -exact -index 1 $list Tk] < 0} {lappend list [list {} Tk]}
    return $list
}
if {![catch {namespace ensemble configure ::info -map} ::ztk::priv::m]} {
    dict set ::ztk::priv::m loaded ::ztk::priv::infoLoaded
    namespace ensemble configure ::info -map $::ztk::priv::m
}
unset -nocomplain ::ztk::priv::m

namespace eval ::safe {}
proc ::safe::loadTk {child args} {
    set use {}
    set display {}
    foreach {opt value} $args {
        switch -- $opt {
            -use {set use $value}
            -display {set display $value}
            default {return -code error "bad option \"$opt\": must be -use or -display"}
        }
    }
    if {[llength $args] % 2} {return -code error "value for \"[lindex $args end]\" missing"}
    if {$use ne ""} {
        # A path of a window of the parent stands for its id.
        if {[string match .* $use]} {
            if {![winfo exists $use]} {return -code error "bad window path name \"$use\""}
            set dpy [winfo screen $use]
            set use [winfo id $use]
        } else {
            set dpy [winfo screen .]
        }
        if {$display ne "" && $display ne $dpy} {
            return -code error "conflicting -display $display and -use $use predicted display $dpy"
        }
        interp eval $child [list set argv [list -use $use]]
    }
    # The app registers its own exit: the alias of the Safe Base stays.
    set exit [interp alias $child exit]
    ::ztk::priv::safeload $child
    if {$exit ne ""} {interp alias $child exit {} {*}$exit}
    set hide {bell clipboard grab menu selection send toplevel wm}
    if {[tk windowingsystem] ne "x11"} {
        lappend hide tk_chooseColor tk_chooseDirectory tk_getOpenFile tk_getSaveFile tk_messageBox
    }
    foreach cmd $hide {
        if {[interp eval $child [list info commands ::$cmd]] ne ""} {interp hide $child $cmd}
    }
    # The commands of ztk that reach the host go.
    foreach cmd {ztk::tray ztk::taskbar ztk::recent ztk::share::sheet ztk::hotkey ztk::dnd tkdnd::drop_target} {
        interp eval $child [list catch [list rename ::$cmd {}]]
    }
    interp eval $child {set ::ztk::priv::tkstate(safe) 1}
    return $child
}

# A load of Tk from a safe child, through the alias load of the Safe
# Base, is not allowed: the parent gives Tk with safe::loadTk.
# The commands of the Safe Base load it on their first call, as the index
# of the Tcl library does, and then the alias is wrapped.
foreach ::ztk::priv::c {interpCreate interpInit interpConfigure interpDelete
        interpAddToAccessPath interpFindInAccessPath setLogCmd} {
    proc ::safe::$::ztk::priv::c {args} [list ::ztk::priv::safeBoot $::ztk::priv::c]
}
unset ::ztk::priv::c
proc ::ztk::priv::safeBoot {cmd} {
    foreach c {interpCreate interpInit interpConfigure interpDelete
            interpAddToAccessPath interpFindInAccessPath setLogCmd} {
        rename ::safe::$c {}
    }
    package forget safe
    package require safe
    ::ztk::priv::safeLoadAlias
    upvar 1 args args
    tailcall ::safe::$cmd {*}$args
}
proc ::ztk::priv::safeLoadAlias {} {
    if {[info commands ::ztk::priv::AliasLoad] ne ""} return
    rename ::safe::AliasLoad ::ztk::priv::AliasLoad
    proc ::safe::AliasLoad {child file args} {
        if {$file eq "" && [string equal -nocase [lindex $args 0] tk]} {
            return -code error "loading Tk into the safe interpreter \"$child\" without safe::loadTk is not allowed"
        }
        tailcall ::ztk::priv::AliasLoad $child $file {*}$args
    }
}

# The ranges of an `edit undo` or `edit redo` of a text with Tcl 9, from
# the marks tk::undoMarkL<n> and tk::undoMarkR<n> of each step: the
# ranges in order, with the ranges that touch made one. It follows the
# proc of the same name of the Tk 9.1 library file text.tcl
# (docs/references/tk.md).
if {[string match 9.* [info tclversion]]} {
    proc ::tk::TextUndoRedoProcessMarks {w} {
        set indices {}
        set undoMarks {}
        foreach mark [$w mark names] {
            if {[string range $mark 0 11] eq "tk::undoMark"} {
                lappend undoMarks $mark
            }
        }
        # A script that watches the widget sees the calls of Tk. With many
        # marks the last one goes first: each other order moves the marks
        # after it, which takes the square of their number.
        set last [lreverse $undoMarks]
        set n [expr {[llength $undoMarks] / 2}]
        set undoMarks [lsort -dictionary $undoMarks]
        foreach L [lrange $undoMarks 0 $n-1] R [lrange $undoMarks $n end] {
            lappend indices [$w index $L] [$w index $R]
            if {$n <= 100} {$w mark unset $L $R}
        }
        if {$n > 100} {$w mark unset {*}$last}
        # One walk over the sorted ranges: a range that starts in the first
        # range of a group belongs to it, and the last one of them that ends
        # after it gives the end of the group.
        set out {}
        set limit {}
        foreach {l r} [lsort -dictionary -stride 2 $indices] {
            if {$limit eq {} || [$w compare $l > $limit]} {
                lappend out $l $r
                set limit $r
            } elseif {[$w compare $r > $limit]} {lset out end $r}
        }
        return $out
    }
}
