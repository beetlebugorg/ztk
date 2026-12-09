# SPDX-License-Identifier: BSD-2-Clause
#! A browser-style window in ztk: a reference for an app with tabs in the
#! title bar, an address bar with suggestions, a toolbar that the user
#! can arrange, and a bookmarks bar. The pages are made up (data.tcl).
#!
#! The window is a column of four rows:
#!
#!   the tab strip     tabs.tcl       in the title bar (ztk::titlebar),
#!                                    or the top row where a platform has
#!                                    no widgets in its title bar
#!   the toolbar       toolbar.tcl    with the address bar (address.tcl)
#!   the bookmarks     bookmarks.tcl
#!   the page          a text widget, below
#!
#! Each row is its own module with a small interface: the tab strip calls
#! back with the id of a tab, and the address bar and the bookmarks with
#! an address. This file joins them: the history of each tab, the page
#! view, the keys, and the theme. browser.css gives the look, on the
#! tokens of Ember.
#!
#!   ztk examples/browser/main.tcl ?options?
#!
#! -size WxH        The size of the window, 960x600 by default.
#! -scheme NAME     light, dark, or system (the default).
#! -tabs N          Opens N tabs at the start.
#! -layout FILE     The file of the toolbar layout, in place of
#!                  toolbar.txt of `tk appdata`.
#! -customize       Starts in the customize mode of the toolbar.
#! -type TEXT       Types TEXT in the address bar, to show suggestions.
#! -test FILE       Sources FILE after the start (tests/browser.tcl).

set here [file dirname [info script]]
foreach part {data icons tabs address toolbar bookmarks} { source [file join $here $part.tcl] }
ztk::style load browser.css
icons::init

proc opt {name {default ""}} {
    set i [lsearch -exact $::argv $name]
    if {$i < 0} { return $default }
    return [lindex $::argv $i+1]
}

namespace eval app {
    variable scheme [opt -scheme system]
    variable page          ;# per tab: the history and the place in it
    array set page {}
}

# Cmd on macOS, Ctrl elsewhere: the label of a key in a menu, and the
# modifier of the bindings.
proc app::accel {key} {
    expr {[tk windowingsystem] eq "aqua" ? "Cmd-$key" : "Ctrl+$key"}
}
proc app::mod {} {
    expr {[tk windowingsystem] eq "aqua" ? "Command" : "Control"}
}

proc app::applyScheme {} {
    variable scheme
    ztk::style scheme $scheme
}

proc app::note {text} {
    ztk::toast $text
}

# ---- the window ----

wm title . Browser
wm geometry . [opt -size 960x600]
wm minsize . 420 300
app::applyScheme

# The tab strip goes in the title bar where the platform takes widgets
# there. Elsewhere it is the first row of the window, with the same code.
if {[catch {ztk::titlebar .} strip]} {
    set strip [frame .strip]
    pack $strip -side top -fill x
}
ztk::class $strip add strip

frame .toolbar
frame .palette
frame .marks
pack .toolbar -side top -fill x
pack .marks -side top -fill x
# The page has the text font of the window, not the fixed font of a text.
set ::family [font actual TkDefaultFont -family]
text .page -wrap word -padx 40 -pady 28 -borderwidth 0 -highlightthickness 0 \
    -state disabled -cursor arrow -font [list $::family 14] -spacing1 2
ztk::class .page add page
pack .page -side top -fill both -expand 1

# ---- the history of each tab ----
# app::page($id) is {pos urls}: the addresses of the tab and the index
# of the one that shows. Back and forward move the index; a new address
# drops the addresses after it.

namespace eval nav {}

proc nav::open {url} {
    set id $::tabs::current
    lassign $::app::page($id) pos urls
    set urls [lrange $urls 0 $pos]
    lappend urls $url
    set ::app::page($id) [list [expr {[llength $urls] - 1}] $urls]
    app::render
}

proc nav::step {d} {
    set id $::tabs::current
    lassign $::app::page($id) pos urls
    set pos [expr {$pos + $d}]
    if {$pos < 0 || $pos >= [llength $urls]} return
    set ::app::page($id) [list $pos $urls]
    app::render
}
proc nav::back {} { step -1 }
proc nav::forward {} { step 1 }
proc nav::reload {} { app::render }

proc nav::url {{id ""}} {
    if {$id eq ""} { set id $::tabs::current }
    lassign $::app::page($id) pos urls
    lindex $urls $pos
}

# ---- the page view ----

.page tag configure h1 -font [list $::family 24 bold] -spacing3 16
.page tag configure p -spacing3 10
.page tag configure link -underline 1

# A link is in the accent of Ember. The pointer over it gives it the fill
# of a hover, and a press gives it the dark accent until the release. A
# click on a link selects no text.
namespace eval page {}

# The colors of the links in the scheme in use: the accent, the fill of a
# hover (the track of Ember over the page), and the accent of a press.
proc page::linkColors {} {
    if {[ztk::style scheme] eq "dark"} {
        lassign {#f2a36c #28292b #f8c8a2} fg fill press
    } else {
        lassign {#a3360e #efefef #6e2308} fg fill press
    }
    .page tag configure link -foreground $fg
    .page tag configure linkhover -background $fill
    .page tag configure linkpress -foreground $press -background $fill
    .page tag raise linkhover
    .page tag raise linkpress
}

# The tag linkN of the link under the pointer, or "".
proc page::linkAt {} {
    lsearch -inline -regexp [.page tag names current] {^link[0-9]+$}
}

# Puts the state STATE (linkhover or linkpress) on the link under the
# pointer, or takes it off with ON 0.
proc page::linkState {state on} {
    set tag [linkAt]
    if {$tag eq ""} return
    if {$on} {
        .page tag add $state {*}[.page tag ranges $tag]
    } else {
        .page tag remove $state 1.0 end
    }
}

page::linkColors
bind . <<SchemeChanged>> +page::linkColors
.page tag bind link <Enter> {.page configure -cursor hand2; page::linkState linkhover 1}
.page tag bind link <Leave> {
    .page configure -cursor arrow
    .page tag remove linkhover 1.0 end
    .page tag remove linkpress 1.0 end
}
# While a link is down, a drag selects no text: the binding of .page
# comes before the class bindings of Text and stops them.
set page::down 0
.page tag bind link <ButtonPress-1> {set page::down 1; page::linkState linkpress 1}
.page tag bind link <ButtonRelease-1> {.page tag remove linkpress 1.0 end}
bind .page <B1-Motion> {if {$page::down} break}
bind .page <ButtonRelease-1> {+if {$page::down} {.page tag remove sel 1.0 end}; set page::down 0}

# Shows the page of the current tab, and its address, title, and the
# state of the buttons.
proc app::render {} {
    set id $::tabs::current
    set url [nav::url]
    set page [data::page $url]
    tabs::title $id [dict get $page title]
    address::show $url
    .page configure -state normal
    .page delete 1.0 end
    .page insert end [dict get $page title] h1 \n
    set n 0
    foreach para [dict get $page paras] {
        foreach piece $para {
            lassign $piece kind a b
            if {$kind eq "text"} {
                .page insert end $a p
            } else {
                set tag link[incr n]
                .page insert end $b [list p link $tag]
                .page tag bind $tag <ButtonRelease-1> [list nav::open $a]
            }
        }
        .page insert end \n p
    }
    .page configure -state disabled
    lassign $::app::page($id) pos urls
    .toolbar.back configure -state [expr {$pos > 0 ? "normal" : "disabled"}]
    .toolbar.forward configure -state [expr {$pos < [llength $urls] - 1 ? "normal" : "disabled"}]
    .toolbar.star configure -image [expr {[bookmarks::has $url] ? "icon-star-on" : [icons::of star]}]
    wm title . "[dict get $page title] – Browser"
}

proc app::bookmarkPage {} {
    set url [nav::url]
    if {$url eq "start" || [bookmarks::has $url]} return
    bookmarks::add $url [dict get [data::page $url] title]
    render
}

proc app::newTab {} {
    set id [tabs::add "New tab" 0]
    set ::app::page($id) {0 start}
    tabs::select $id
    address::focus
}

# ---- the parts ----

tabs::init $strip \
    onselect {apply {{id} { app::render }}} \
    onclose {apply {{id} { unset -nocomplain app::page($id) }}} \
    onnew app::newTab

set layout [opt -layout [file join [tk appdata] toolbar.txt]]
toolbar::init .toolbar .palette $layout
address::init .toolbar.address nav::open
toolbar::adopt .toolbar.address
toolbar::arrange
bind .toolbar <<Customize>> {
    .toolbar.address.e state [expr {%d ? "disabled" : "!disabled"}]
}

bookmarks::init .marks nav::open
foreach name $::data::bookmarks { bookmarks::add $name.example [data::title $name.example] }

# ---- the keys ----

set m [app::mod]
bind all <$m-t> {app::newTab; break}
bind all <$m-w> {tabs::close $::tabs::current; break}
bind all <$m-l> {address::focus; break}
bind all <$m-r> {nav::reload; break}
bind all <$m-bracketleft> {nav::back; break}
bind all <$m-bracketright> {nav::forward; break}
bind all <Control-Tab> {
    set i [lsearch $::tabs::order $::tabs::current]
    tabs::select [lindex $::tabs::order [expr {($i + 1) % [llength $::tabs::order]}]]
    break
}

# ---- the start ----

app::newTab
set n [opt -tabs 1]
set starts {orbit.example/today fern.example/bread harbor.example/tides pebble.example lantern.example
    maple.example/ridge quill.example meadow.example copper.example tidal.example juniper.example cinder.example}
for {set i 0} {$i < $n} {incr i} {
    if {$i > 0} { app::newTab }
    nav::open [lindex $starts [expr {$i % [llength $starts]}]]
}
focus .page
if {"-customize" in $argv} { toolbar::customize 1 }
if {[set t [opt -type]] ne ""} {
    update
    address::focus
    set ::address::text $t
    address::typed x
}
if {[set f [opt -test]] ne ""} { source $f }
