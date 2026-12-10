# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The extension of ztk to the search panel of Flight Manual (web/find.tcl
# and web/panel.tcl of beetlebugorg/flight-manual, ztk#816). It runs in
# ztcl in the browser after those files, with the capabilities "dom",
# "dom-html", and "event" only. tools/site-prepare.tcl puts the line
# `set ztk::search::widgets {...}` before it: the slugs of the widgets
# that have a picture assets/looks/SLUG/default-light.png and -dark.png
# (tools/ref-looks.tcl). A build can also put
# `set ztk::search::samples {...}`: the slugs of the commands with the
# pictures of tools/samples.tcl in assets/samples/SLUG/LOOK-SCHEME.png,
# and `set ztk::search::look NAME` (linux, windows, macos, or mobile).
# With no look from the build, the look is the one of the reader's
# system (systemLook).
#
# The pane of a command or a subcommand: the picture of the widget with
# its default options, light or dark as the page is, and below it the
# part of its reference page as the page shows it (pane/N.txt), or the
# usage line and the first example as a terminal. A command with samples
# shows its sample in place of the picture: in the look that the query
# names (Windows, macOS, Linux, or a phone: mobile, phone, touch, iOS,
# Android), else in the look of the reader's system, and on a narrow
# screen in the mobile look (a media query of the <picture>, so no
# script runs on a resize).

# The look of the system of the reader: from the user agent that the
# page puts into <meta name="ztk-ua"> with the count of touch points
# ("... touch=N"). A phone or a tablet is mobile, an iPad too (it says
# Macintosh, with touch points), then macOS, Windows, and Linux for the
# rest. A page with no such <meta> gets linux.
namespace eval ztk::search {}
proc ztk::search::systemLook {{ua ""}} {
    if {$ua eq "" && [llength [info commands dom]]} {
        set meta [dom query {meta[name="ztk-ua"]}]
        if {$meta ne ""} { set ua [dom attr $meta content] }
    }
    set touch [expr {[regexp {touch=(\d+)} $ua -> n] ? $n : 0}]
    if {[regexp {iPhone|iPad|iPod|Android|Mobile} $ua]} { return mobile }
    if {[regexp {Macintosh|Mac OS X} $ua]} { return [expr {$touch > 1 ? "mobile" : "macos"}] }
    if {[regexp {Windows} $ua]} { return windows }
    return linux
}

namespace eval ztk::search {
    variable widgets
    variable samples
    variable look
    if {![info exists widgets]} { set widgets {} }
    if {![info exists samples]} { set samples {} }
    if {![info exists look]} { set look [systemLook] }
    # The width in CSS pixels at and below which a screen is narrow.
    variable narrow 600
}

# The look that QUERY names, or "".
proc ztk::search::queryLook {query} {
    set q [string tolower $query]
    foreach {re look} {
        {\m(mobile|phones?|touch|ios|iphone|ipad|android)\M} mobile
        {\m(windows|win32|fluent)\M} windows
        {\m(macos|mac|aqua|osx)\M} macos
        {\m(linux|wayland|x11)\M} linux
    } {
        if {[regexp $re $q]} { return $look }
    }
    return ""
}

# The sources of the <picture> of a sample, in order: a list of the
# media query (empty for the <img>) and the file. BASE is the folder of
# the sample, with a "/" at its end.
proc ztk::search::sources {base query} {
    variable look
    variable narrow
    set dark "(prefers-color-scheme: dark)"
    set named [queryLook $query]
    set out {}
    if {$named eq ""} {
        set named $look
        if {$look ne "mobile"} {
            set small "(max-width: ${narrow}px)"
            lappend out "$small and $dark" ${base}mobile-dark.png $small ${base}mobile-light.png
        }
    }
    lappend out $dark $base$named-dark.png {} $base$named-light.png
    return $out
}

# The slug of a page of the reference: reference/ttk-button/ is
# ttk-button.
proc ztk::search::slug {page} {
    lindex [split [string trim $page /] /] end
}

# The pane of a command or a subcommand, in EL. On the search page,
# panel.tcl puts "Run it here" above the pane; the drop-down of the
# header gets it here, at the same place. An error of the pane goes into
# the attribute data-ztk-error of EL, where a test and a reader with the
# inspector of the browser find it: panel.tcl writes it only to the
# standard error of the interpreter, which the page does not show.
proc ztk::search::preview {el r query} {
    # Only Tcl runs in the page. The search page can start before
    # tabs.js gives the language, so its run box goes here.
    if {[lang] ne "Tcl"} {
        foreach x [dom queryAll $el .fm-run] { dom remove $x }
    }
    if {!$::fm::panel::page && $::fm::panel::live && [lang] eq "Tcl" && [dict get $r kind] in {command subcommand} && [dict get $r data] ne ""} {
        fm::panel::runBox $el $r
    }
    if {[catch {previewBody $el $r $query} msg]} {
        dom attr $el data-ztk-error $msg
        return -code error $msg
    }
}

proc ztk::search::previewBody {el r query} {
    variable widgets
    variable samples
    set slug [slug [dict get $r page]]
    # The live window of the widget comes first: the reader can use it.
    set ls [liveSlug $r]
    if {$ls ne "" && [liveLook $el $r $ls]} {
        # The usage line and the first example follow, with "Run it here".
    } elseif {[partIn $el $r $slug]} {
        # The part of the page shows the sheet of the widget: one sample,
        # its states, and its colors. Then the pane needs no picture of
        # its own.
        return
    } elseif {$slug in $samples} {
        sample $el $r $slug $query
    } elseif {$slug in $widgets} {
        look $el $r $slug
    }
    # Else the usage line and the first example.
    commandBody $el $r $query
}

# The part of the page of the result R in EL, as fm::panel::partPreview
# shows it, with a note above it when the language of the menu is not
# Tcl and the command SLUG has no example in that language. 1 when the
# pane has the part.
proc ztk::search::partIn {el r slug} {
    variable langCode
    set l [lang]
    set n ""
    if {$l ne "Tcl" && ![dict exists $langCode $slug $l]} {
        set n [dom create p]
        dom class $n add lang-note
        dom text $n "The code of this command is in Tcl only."
        dom append $el $n
    }
    if {[fm::panel::partPreview $el $r]} { return 1 }
    if {$n ne ""} { dom remove $n }
    return 0
}

# The language of the menu of the page (docs/site/tabs.js keeps it in
# the attribute data-lang of <body>): Tcl, C, Zig, Go, or Rust.
proc ztk::search::lang {} {
    set b [dom query body]
    set l [expr {$b eq "" ? "" : [dom attr $b data-lang]}]
    expr {$l eq "" ? "Tcl" : $l}
}

# The pane of a command after its picture: the usage line, the
# description, the first example, and the options. In C, Zig, Go, and
# Rust, the example is the first example of the page of the reference in
# that language (langCode, of assets/ztk-lang.tcl), with no "Run it
# here": only Tcl runs in the page. A command with no example in that
# language shows the Tcl example, with a note.
proc ztk::search::commandBody {el r query} {
    variable langCode
    set l [lang]
    if {$l eq "Tcl"} { return [fm::panel::commandPreview $el $r $query] }
    set u [dom create p]
    dom class $u add fm-usage
    dom text $u [dict get $r line]
    dom append $el $u
    fm::panel::describe $el $r
    set slug [slug [dict get $r page]]
    if {[dict exists $langCode $slug $l]} {
        set box [dom create div]
        dom class $box add ztk-lang-ex
        dom attr $box data-lang $l
        dom html $box [dict get $langCode $slug $l]
        dom append $el $box
    } else {
        set n [dom create p]
        dom class $n add lang-note
        dom text $n "No $l version of this example yet: it is in Tcl."
        dom append $el $n
        set x [dict get $r data]
        if {$x ne ""} {
            regexp {^(.*?)(?: => (.*))?$} $x -> code out
            fm::panel::codeBlock $el $code 1 $out
        }
    }
    fm::panel::related $el $r
}

# The menu of the language changed: "Run it here" only in Tcl, and the
# pane again in the new language.
proc ztk::search::langChanged {} {
    if {$::fm::panel::live} { set fm::panel::runHere [expr {[lang] eq "Tcl"}] }
    fm::panel::again
}

# The picture of the widget SLUG with its default options.
proc ztk::search::look {el r slug} {
    set base ${::fm::panel::root}assets/looks/$slug/default
    set pic [dom create picture]
    set dark [dom create source]
    dom attr $dark media "(prefers-color-scheme: dark)"
    dom attr $dark srcset $base-dark.png
    set img [dom create img]
    dom attr $img src $base-light.png
    dom attr $img alt "The widget [dict get $r title] of ztk with its default options."
    dom attr $img loading lazy
    dom attr $img class ztk-look
    dom append $pic $dark
    dom append $pic $img
    dom append $el $pic
}
# The sample of the command SLUG (tools/samples.tcl).
proc ztk::search::sample {el r slug query} {
    set pic [dom create picture]
    set img [dom create img]
    foreach {media file} [sources ${::fm::panel::root}assets/samples/$slug/ $query] {
        if {$media eq ""} {
            dom attr $img src $file
            continue
        }
        set src [dom create source]
        dom attr $src media $media
        dom attr $src srcset $file
        dom append $pic $src
    }
    dom attr $img alt "A sample of [dict get $r title] in ztk."
    dom attr $img loading lazy
    dom attr $img class ztk-look
    dom append $pic $img
    dom append $el $pic
}
fm::panel::preview command ztk::search::preview
fm::panel::preview subcommand ztk::search::preview
fm::panel::preview option ztk::search::optionPreview

# The pane of an option: the part of its page, as the panel shows it with
# no preview of its own, and below it the block "Set and get" of the
# option in the language of the menu (ztk#1868). The part of a page ends
# at about 2,400 characters, before the block of the page, so the pane
# makes the block with the procs of the page (docs/site/langopt.tcl) and
# the options of optCode (assets/ztk-lang.tcl).
proc ztk::search::optionPreview {el r query} {
    if {[catch {
        if {![fm::panel::partPreview $el $r]} { fm::panel::commandPreview $el $r $query }
        optionBlock $el $r
    } msg]} {
        dom attr $el data-ztk-error $msg
        return -code error $msg
    }
}

proc ztk::search::optionBlock {el r} {
    variable optCode
    set slug [slug [dict get $r page]]
    set o [dict get $r anchor]
    if {![dict exists $optCode $slug opts $o]} { return }
    set w [dict get $optCode $slug w]
    lassign [dict get $optCode $slug opts $o] packed v
    set h [dom create p]
    dom class $h add ref-sg
    dom text $h "Set and get"
    dom append $el $h
    set l [lang]
    if {$l eq "Tcl"} {
        set lines {}
        foreach {mark text} [ztk::langopt::tcl $w $o $v] {
            lappend lines [expr {$mark in {"" "#"} ? $text : "$mark $text"}]
        }
        fm::panel::codeBlock $el [join $lines \n]
        return
    }
    lassign [ztk::langopt::code [string tolower $l] $w [ztk::langopt::unpack $o $packed] $v] kind text
    if {$kind eq "pre"} {
        fm::panel::codeBlock $el $text
    } else {
        set n [dom create p]
        dom class $n add lang-note
        dom html $n $text
        dom append $el $n
    }
}

# --- The widget strip of the search page ---
#
# Each widget among the results of the search page, as a row of small
# cells above the list (fm::panel::strip): the picture of the widget,
# as in the pane, and its name. A click on a cell selects its result and
# opens its pane. The row shows with two widgets or more.

namespace eval ztk::search {
    # The cells of the strip, for the next query.
    variable cells {}
    # The most cells in the row.
    variable stripMax 24
}

# The picture of the widget SLUG in the cell CELL: the sample when the
# command has one, else the look with the default options.
proc ztk::search::cellPicture {cell slug title query} {
    variable samples
    variable make
    variable fonts
    set img [dom create img]
    dom attr $img alt ""
    # With the module of ztk and its fonts, the picture of this
    # interpreter, in the scheme of the page.
    if {$::fm::panel::live && $fonts && [dict exists $make $slug] && [set s [shot $slug]] ne ""} {
        dom attr $img src [lindex $s 0]
        dom append $cell $img
        return
    }
    set pic [dom create picture]
    if {$slug in $samples} {
        set files [sources ${::fm::panel::root}assets/samples/$slug/ $query]
    } else {
        set base ${::fm::panel::root}assets/looks/$slug/default
        set files [list "(prefers-color-scheme: dark)" $base-dark.png {} $base-light.png]
    }
    foreach {media file} $files {
        if {$media eq ""} {
            dom attr $img src $file
            continue
        }
        set src [dom create source]
        dom attr $src media $media
        dom attr $src srcset $file
        dom append $pic $src
    }
    dom attr $img loading lazy
    dom append $pic $img
    dom append $cell $pic
}

# The hook of fm::panel::onShow: the strip of the query Q with the
# results SHOWN.
proc ztk::search::strip {q shown} {
    variable widgets
    variable samples
    variable cells
    variable stripMax
    set box [fm::panel::strip]
    if {$box eq ""} { return }
    foreach c $cells { dom remove $c }
    set cells {}
    set seen {}
    set i -1
    foreach r $shown {
        incr i
        if {[dict get $r kind] ne "command" || [dict get $r anchor] ne ""} { continue }
        set slug [slug [dict get $r page]]
        if {[dict exists $seen $slug] || ($slug ni $widgets && $slug ni $samples)} { continue }
        dict set seen $slug 1
        set b [dom create button]
        dom attr $b type button
        dom class $b add ztk-cell
        dom attr $b aria-label "Show [dict get $r title]"
        set frame [dom create span]
        dom class $frame add ztk-cell-pic
        cellPicture $frame $slug [dict get $r title] $q
        dom append $b $frame
        set t [dom create span]
        dom class $t add ztk-cell-name
        dom text $t [dict get $r title]
        dom append $b $t
        dom on $b click [list fm::panel::pick $i]
        dom append $box $b
        lappend cells $b
        if {[llength $cells] >= $stripMax} { break }
    }
    fm::panel::hide $box [expr {[llength $cells] < 2}]
}
if {[llength [info commands fm::panel::onShow]]} { fm::panel::onShow ztk::search::strip }

# The filter widget: of the search field: "widget:but" keeps the
# commands of the widgets, such as button and ttk::button, and the
# field completes their names (fm::find::filter of Flight Manual).
proc ztk::search::isWidget {r} {
    variable widgets
    variable samples
    if {[dict get $r kind] ne "command"} { return 0 }
    set slug [slug [dict get $r page]]
    expr {$slug in $widgets || $slug in $samples}
}
if {[llength [info commands fm::find::filter]]} { fm::find::filter widget ztk::search::isWidget }

# --- Live widgets (ztk#1404) ---
#
# With the module of ztk (fm::panel::live 1, <meta name="fm-ztk">), the
# panel runs in ztk.wasm and draws each widget itself, in the scheme of
# the page. A cell of the strip gets a picture of `ztk::snapshot` of this
# interpreter. The pane gets a live window of the widget, which the
# reader can use with the pointer and the keys, over its picture. "Run
# it here" runs the example of a command in a live window. The widget is
# the widget of the picture assets/looks/SLUG/default: the build puts
# `set ztk::search::make {SLUG {WIDGET OPTIONS} ...}` before this file
# (tools/ref-looks.tcl writes the list), and docs/site/ref-widget.tcl,
# before this part, makes it. The pictures of assets/looks/ stay until
# the fonts of ztk come, and for a page with no WebAssembly.

namespace eval ztk::search {
    variable make
    if {![info exists make]} { set make {} }
    # The data URLs of the pictures by slug, for the scheme of now.
    variable shots {}
    # 1 after the fonts of ztk came.
    variable fonts 0
}

# The slug of the widget of the result R, or "" when the panel cannot
# draw it.
proc ztk::search::liveSlug {r} {
    variable make
    if {!$::fm::panel::live || [dict get $r kind] ni {command subcommand}} { return "" }
    set slug [slug [dict get $r page]]
    expr {[dict exists $make $slug] ? $slug : ""}
}

# The picture of the widget SLUG as a data URL, and its size in logical
# pixels: a list of the URL, the width, and the height, or "".
proc ztk::search::shot {slug} {
    variable make
    variable shots
    if {[dict exists $shots $slug]} { return [dict get $shots $slug] }
    lassign [dict get $make $slug] widget with
    destroy .ztkshot
    ttk::frame .ztkshot -padding 8
    pack .ztkshot
    if {[catch {
        ref::widget .ztkshot $widget $with ""
        update idletasks
        list data:image/png\;base64,[ztk::snapshot .ztkshot] [winfo reqwidth .ztkshot] [winfo reqheight .ztkshot]
    } out]} { set out "" }
    destroy .ztkshot
    dict set shots $slug $out
    return $out
}

# The code of a live window of the widget SLUG: the procs of
# ref-widget.tcl and the widget in a ttk::frame with a padding of 8.
proc ztk::search::liveCode {slug} {
    variable make
    lassign [dict get $make $slug] widget with
    set code "namespace eval ::ref {}\n"
    foreach p {ref::setup ref::widget} {
        append code [list proc $p [info args $p] [info body $p]] \n
    }
    append code "ref::setup\nttk::frame .f -padding 8\npack .f\n"
    append code [list ref::widget .f $widget $with ""] \n
}

# The pane: the picture of the widget, and over it the live window of
# the same size, when the fonts came.
proc ztk::search::liveLook {el r slug} {
    variable fonts
    set s [expr {$fonts ? [shot $slug] : ""}]
    if {$s eq ""} { return 0 }
    lassign $s url w h
    set wrap [dom create div]
    dom class $wrap add ztk-live-look
    dom style $wrap width ${w}px
    dom style $wrap height ${h}px
    set img [dom create img]
    dom attr $img src $url
    dom attr $img alt "The widget [dict get $r title] of ztk with its default options."
    dom append $wrap $img
    set box [fm::panel::liveBox [liveCode $slug] $w $h]
    if {$box ne ""} { dom append $wrap $box }
    dom append $el $wrap
    return 1
}

# A run of "Run it here" draws a window for a widget command.
proc ztk::search::drawsWindow {r} {
    expr {[liveSlug $r] ne ""}
}

# The fonts came, or the scheme changed: the pictures again.
proc ztk::search::liveRedraw {} {
    variable shots {}
    variable fonts 1
    fm::panel::again
}

# The code of a run of "Run it here": the example, and then a pack of
# each widget of "." that the example did not show, so the live window
# shows the widget of the example. The result is the result of the
# example.
proc ztk::search::runCode {code} {
    return "try [list $code] on ok {r} {\n    foreach w \[winfo children .\] { if {\[winfo manager \$w\] eq {}} { pack \$w } }\n    set r\n}"
}

namespace eval ztk::search { variable langCode {}; variable optCode {} }
if {[set m [dom query {.lang-switch select}]] ne ""} { dom on $m change ztk::search::langChanged }

if {$::fm::panel::live} {
    set fm::panel::runHere [expr {[ztk::search::lang] eq "Tcl"}]
    set fm::panel::runWrap ztk::search::runCode
    set fm::panel::runWindow ztk::search::drawsWindow
    fm::panel::onLive ztk::search::liveRedraw
}
