# SPDX-License-Identifier: BSD-2-Clause
#
# The extension of ztk to the search panel of Flight Manual (web/find.tcl
# and web/panel.tcl of beetlebugorg/flight-manual, ztk#816). It runs in
# ztcl in the browser after those files, with the capabilities "dom",
# "dom-html", and "event" only. tools/build-docs.py puts the line
# `set ztk::search::widgets {...}` before it: the slugs of the widgets
# that have a picture assets/looks/SLUG/default-light.png and -dark.png
# (tools/ref-looks.tcl).
#
# The pane of a command or a subcommand: the picture of the widget with
# its default options, light or dark as the page is, and below it the
# part of its reference page as the page shows it (pane/N.txt), or the
# usage line and the first example as a terminal.

namespace eval ztk::search {
    variable widgets
    if {![info exists widgets]} { set widgets {} }
}

# The slug of a page of the reference: reference/ttk-button/ is
# ttk-button.
proc ztk::search::slug {page} {
    lindex [split [string trim $page /] /] end
}

proc ztk::search::preview {el r query} {
    variable widgets
    set slug [slug [dict get $r page]]
    if {$slug in $widgets} { look $el $r $slug }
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
fm::panel::preview command ztk::search::preview
fm::panel::preview subcommand ztk::search::preview
