# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The made-up web of the example: the pages, the bookmarks, and the
#! history that the address bar suggests from. Each site has the
#! reserved top-level domain .example, so no address is a real one.
#!
#! A page is a dict: its title and its paragraphs. `data::page URL`
#! gives the page of an address, a page of search results for a
#! search address, and a "not found" page for any other address.

namespace eval data {
    variable sites {
        lantern.example  {Lantern Notes}    {Notes that keep their place in the dark.}
        harbor.example   {Harbor Maps}      {Charts of the bay, the piers, and the tide times.}
        fern.example     {Fern Recipes}     {Soups and breads from a small kitchen garden.}
        quill.example    {Quill Journal}    {A diary with a page for each day of the year.}
        orbit.example    {Orbit Weather}    {The forecast for the next ten days, hour by hour.}
        meadow.example   {Meadow Club}      {The garden club: seed swaps on the first Sunday.}
        copper.example   {Copper Kitchen}   {Pans, knives, and the care of a cast iron skillet.}
        tidal.example    {Tidal Radio}      {Slow music for a long evening.}
        pebble.example   {Pebble Books}     {A small shop of used books, sorted by the color of the cover.}
        maple.example    {Maple Trails}     {Walks through the hills, with the length and the climb of each.}
        cinder.example   {Cinder Games}     {Board games for two to six players.}
        juniper.example  {Juniper Tea}      {Leaves, cups, and the time to steep each tea.}
    }
    # The pages of the bookmarks bar, in order.
    variable bookmarks {lantern harbor fern quill orbit meadow copper tidal pebble maple cinder juniper}
    # The addresses visited before, most recent first.
    variable history {
        orbit.example/today fern.example/bread harbor.example/tides
        pebble.example/blue lantern.example maple.example/ridge
    }
}

# The title of the site of an address, or "".
proc data::title {url} {
    variable sites
    if {[info exists ::app::titles($url)]} { return $::app::titles($url) }
    set host [lindex [split $url /] 0]
    foreach {h name -} $sites { if {$h eq $host} { return $name } }
    return ""
}

# The page of an address: a dict with a title and its paragraphs. A
# paragraph is a list of pieces: {text STRING} or {link URL STRING}.
proc data::page {url} {
    variable sites
    if {$url eq "" || $url eq "start"} {
        set p [list {text "Pick a place to start: "}]
        foreach {h name -} $sites { lappend p [list link $h $name] {text "  "} }
        return [dict create title "New tab" paras [list $p]]
    }
    if {[string match search:* $url]} {
        set q [string range $url 7 end]
        set paras [list [list [list text "Results for \u201c$q\u201d"]]]
        foreach {h name about} $sites {
            if {[string match -nocase *$q* "$name $about"]} {
                lappend paras [list [list link $h $name] [list text " \u2013 $about"]]
            }
        }
        if {[llength $paras] == 1} { lappend paras [list {text "Nothing matches."}] }
        return [dict create title "Search: $q" paras $paras]
    }
    set host [lindex [split $url /] 0]
    set rest [join [lrange [split $url /] 1 end] /]
    foreach {h name about} $sites {
        if {$h ne $host} continue
        set paras [list [list [list text $about]]]
        if {$rest ne ""} { lappend paras [list [list text "This is the page \u201c$rest\u201d of $name."]] }
        set next [neighbor $h]
        lappend paras [list {text "See also "} [list link $next [title $next]] {text .}]
        return [dict create title [expr {$rest eq "" ? $name : "$name \u2013 $rest"}] paras $paras]
    }
    dict create title "Not found" paras [list \
        [list [list text "No page has the address $url."]] \
        [list {link start "Back to the start page"}]]
}

# The next site of the list, for a link on each page.
proc data::neighbor {host} {
    variable sites
    set hosts [lmap {h - -} $sites {set h}]
    lindex $hosts [expr {([lsearch $hosts $host] + 1) % [llength $hosts]}]
}

# The suggestions for the text of the address bar: up to six
# {kind url title}: the search, and the history and the sites that match.
# The search is first, unless the text starts the address of a page of the
# history or of a site: that page is first then, so Return opens it.
proc data::suggest {text} {
    variable sites
    variable history
    set text [string trim $text]
    if {$text eq ""} { return {} }
    set out [list [list search search:$text "Search for “$text”"]]
    foreach url $history {
        if {[string match -nocase $text* $url]} {
            set out [list [list history $url [title $url]] {*}$out]
            break
        }
    }
    if {[llength $out] == 1} {
        foreach {h name about} $sites {
            if {[string match -nocase $text* $h]} {
                set out [list [list site $h $name] {*}$out]
                break
            }
        }
    }
    set seen [lmap row $out {lindex $row 1}]
    foreach url $history {
        if {$url ni $seen && [string match -nocase *$text* "$url [title $url]"]} {
            lappend out [list history $url [title $url]]
            lappend seen $url
        }
    }
    foreach {h name about} $sites {
        if {$h in $seen} continue
        if {[string match -nocase *$text* "$h $name"]} { lappend out [list site $h $name] }
    }
    lrange $out 0 5
}

# The address that the text of the address bar opens: an address with a
# dot and no space as it is, other text as a search.
proc data::resolve {text} {
    set text [string trim $text]
    if {$text eq ""} { return start }
    # A full address of the web views stays as it is.
    if {[info exists ::web::on] && $::web::on && [regexp {^[a-z][a-z0-9+.-]*://} $text]} { return $text }
    if {[string first . $text] > 0 && [string first " " $text] < 0} {
        regsub {^[a-z]+://} $text {} text
        return $text
    }
    return search:$text
}
