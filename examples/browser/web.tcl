# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The real pages: a `ztk::webview` for each tab, when the app has the
#! grant of the web view (`ztk --allow webview main.tcl`). With no grant
#! the example shows the made-up pages of data.tcl in a text widget, as
#! before, so it runs with no network.
#!
#! Each tab keeps its own web view, so a tab keeps its page, its scroll,
#! and its history when another tab shows. Only the view of the current
#! tab is packed. The web view of the engine keeps the history of the
#! tab; this module keeps a copy of it from the loads, for the state of
#! the back and forward buttons.
#!
#! The new-tab page is HTML of this module: a search field and a tile
#! for each bookmark. The views use WebKit by default. `-engine chromium`
#! of main.tcl asks for the Chromium engine (`ztk get chromium`, `--allow
#! chromium`).

namespace eval web {
    variable on 0          ;# 1: the pages are web views
    variable box ""        ;# the frame of the views
    variable engine webkit ;# the value of -engine of each view
    variable onload {}     ;# command prefix: id url, after a load
    variable ontitle {}    ;# command prefix: id title
    variable onview {}     ;# command prefix: id view, after a new view
    variable hist          ;# per tab: {pos urls}, from the loads
    variable step          ;# per tab: the step of back or forward that waits
    array set hist {}
    array set step {}
    variable search "https://duckduckgo.com/?q="
}

# Turns the web views on when the grant allows them. Gives 1 or 0.
proc web::init {box engine onload ontitle} {
    variable on
    set ::web::box $box
    set ::web::engine $engine
    set ::web::onload $onload
    set ::web::ontitle $ontitle
    if {[catch {ztk::webview $box.probe -engine $engine} err]} {
        set on 0
        return 0
    }
    # The widget falls back to the web view of the system when the engine
    # cannot open, such as with no package of Chromium. Say why.
    set why [$box.probe engine -reason]
    if {$why ne ""} { puts stderr "browser: -engine $engine: $why" }
    destroy $box.probe
    set on 1
    return 1
}

proc web::view {id} { return $::web::box.v$id }

# The view of the tab `id`, made at its first use.
proc web::ensure {id} {
    variable engine
    set w [view $id]
    if {[winfo exists $w]} { return $w }
    ztk::webview $w -engine $engine -borderwidth 0
    bind $w <<WebviewLoaded>> [list web::loaded $id %d]
    bind $w <<WebviewCodecs>> {ztk::webview::offerCodecs %W %d}
    # With no Chromium on this computer, offer its download once.
    if {$engine eq "chromium"} { after idle [list ztk::webview::offerEngine $w] }
    bind $w <<WebviewTitle>> [list web::titled $id %d]
    $w bind open [list web::openFromPage $id]
    set ::web::hist($id) {-1 {}}
    if {$::web::onview ne ""} { {*}$::web::onview $id $w }
    return $w
}

# Shows the view of the tab `id`.
proc web::show {id} {
    variable box
    set w [ensure $id]
    foreach c [pack slaves $box] { if {$c ne $w} { pack forget $c } }
    if {[winfo manager $w] eq ""} { pack $w -fill both -expand 1 }
}

proc web::close {id} {
    destroy [view $id]
    unset -nocomplain ::web::hist($id) ::web::step($id)
}

# The address of a text of the address bar: an address with a dot and no
# space as it is (https:// when it has no scheme), other text a search.
proc web::resolve {text} {
    variable search
    set text [string trim $text]
    if {$text eq "" || $text eq "start"} { return start }
    if {[regexp {^[a-z][a-z0-9+.-]*:} $text] && ![string match search:* $text]} { return $text }
    if {[string match search:* $text]} { set text [string range $text 7 end] }
    if {[string first . $text] > 0 && [string first " " $text] < 0} { return https://$text }
    if {$text eq "localhost" || [string match localhost:* $text]} { return http://$text }
    return $search[urlEncode $text]
}

proc web::urlEncode {s} {
    set out ""
    foreach b [split [encoding convertto utf-8 $s] ""] {
        scan $b %c c
        if {[string match {[A-Za-z0-9._~-]} $b]} { append out $b } elseif {$c == 32} { append out + } else { append out [format %%%02X $c] }
    }
    return $out
}

proc web::open {id url} {
    set w [ensure $id]
    set url [resolve $url]
    if {$url eq "start"} {
        $w html [startPage]
    } else {
        $w load $url
    }
}

proc web::back {id} { stepBy $id -1 }
proc web::forward {id} { stepBy $id 1 }
proc web::stepBy {id d} {
    lassign $::web::hist($id) pos urls
    set to [expr {$pos + $d}]
    if {$to < 0 || $to >= [llength $urls]} return
    set ::web::step($id) $d
    if {$d < 0} { [view $id] back } else { [view $id] forward }
}
proc web::reload {id} { [view $id] reload }

# {canBack canForward} of the tab.
proc web::canStep {id} {
    if {![info exists ::web::hist($id)]} { return {0 0} }
    lassign $::web::hist($id) pos urls
    list [expr {$pos > 0}] [expr {$pos < [llength $urls] - 1}]
}

proc web::url {id} {
    if {![info exists ::web::hist($id)]} { return start }
    lassign $::web::hist($id) pos urls
    if {$pos < 0} { return start }
    lindex $urls $pos
}

# A load of the main frame: the copy of the history moves.
proc web::loaded {id url} {
    if {$url eq "about:blank"} { set url start }
    lassign $::web::hist($id) pos urls
    if {[info exists ::web::step($id)]} {
        incr pos $::web::step($id)
        unset ::web::step($id)
    } elseif {$pos < 0 || [lindex $urls $pos] ne $url} {
        set urls [lrange $urls 0 $pos]
        lappend urls $url
        set pos [expr {[llength $urls] - 1}]
    }
    set ::web::hist($id) [list $pos $urls]
    {*}$::web::onload $id $url
}

proc web::titled {id title} {
    {*}$::web::ontitle $id $title
}

# `ztk.call('open', url)` of the new-tab page.
proc web::openFromPage {id url} {
    open $id $url
    return
}

proc web::html {s} {
    string map {& &amp; < &lt; > &gt; \" &quot;} $s
}

# The new-tab page: a search field and the bookmarks as tiles, in the
# colors of the scheme.
proc web::startPage {} {
    set dark [expr {[ztk::style scheme] eq "dark"}]
    lassign [expr {$dark ? {#1c1c1e #f2f2f2 #2c2c2e #f2a36c #3a3a3c} : {#fafafa #1d1d1f #ffffff #a3360e #e2e2e2}}] bg fg card accent line
    set tiles ""
    foreach item [bookmarks::flat] {
        lassign $item url title
        set letter [string toupper [string index [regsub {^(https?://)?(www\.)?} $url {}] 0]]
        append tiles "<a class=tile href=\"[html $url]\"><span class=icon>[html $letter]</span><span class=name>[html $title]</span></a>"
    }
    set search [html $::web::search]
    return "<!doctype html><html><head><meta charset=utf-8><title>New tab</title><style>
body{margin:0;background:$bg;color:$fg;font:15px system-ui,-apple-system,'Segoe UI',sans-serif;display:flex;flex-direction:column;align-items:center}
form{margin:12vh 0 40px;width:min(560px,86vw)}
input{box-sizing:border-box;width:100%;padding:12px 18px;border-radius:24px;border:1px solid $line;background:$card;color:$fg;font:inherit;outline:none}
input:focus{border-color:$accent}
.tiles{display:grid;grid-template-columns:repeat(auto-fill,96px);gap:14px;width:min(640px,90vw);justify-content:center}
.tile{display:flex;flex-direction:column;align-items:center;gap:8px;text-decoration:none;color:$fg;padding:12px 4px;border-radius:10px}
.tile:hover{background:$card}
.icon{width:44px;height:44px;border-radius:12px;background:$card;border:1px solid $line;display:grid;place-items:center;font-weight:600;color:$accent}
.name{font-size:12px;text-align:center;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;max-width:90px}
</style></head><body>
<form onsubmit=\"event.preventDefault();const q=this.q.value.trim();if(q)ztk.call('open',q)\"><input name=q autofocus placeholder=\"Search or type an address\"></form>
<div class=tiles>$tiles</div></body></html>"
}
