# SPDX-License-Identifier: BSD-2-Clause
#
# The extension of ztk to the search panel of Flight Manual (web/find.tcl
# and web/panel.tcl of beetlebugorg/flight-manual, ztk#816). It runs in
# ztcl in the browser after those files, with the capabilities "dom",
# "dom-html", and "event" only. tools/build-docs.py puts the line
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

proc ztk::search::preview {el r query} {
    variable widgets
    variable samples
    set slug [slug [dict get $r page]]
    if {$slug in $samples} {
        sample $el $r $slug $query
    } elseif {$slug in $widgets} {
        look $el $r $slug
    }
    # The part of the page as the page shows it (pane/N.txt), else the
    # usage line and the first example.
    if {![fm::panel::partPreview $el $r]} { fm::panel::commandPreview $el $r $query }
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
    set pic [dom create picture]
    set img [dom create img]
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
    dom attr $img alt ""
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
