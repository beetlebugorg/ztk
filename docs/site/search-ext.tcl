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
# and `set ztk::search::look NAME`, the look of the reader's system
# (linux, windows, macos, or mobile).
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

namespace eval ztk::search {
    variable widgets
    variable samples
    variable look
    if {![info exists widgets]} { set widgets {} }
    if {![info exists samples]} { set samples {} }
    if {![info exists look]} { set look linux }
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
