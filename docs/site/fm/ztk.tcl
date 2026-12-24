# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The plugin of the ztk docs site. It has the parts of
# tools/build-docs.py of ztk that only the ztk site uses:
#
# - pages: the key within of each step of a game tutorial, the pages of
#   docs/references/, and the pages of the widget
#   reference from zig-out/fm/pages.json (tools/site-prepare.tcl), with
#   each refdoc: link and each refdoc-look: picture resolved, and the
#   contact sheet of the samples of each widget below its <h1>;
# - source: the comment lines of the Markdown. A live marker before a
#   tcl block (<!-- live -->, <!-- widget: NAME; ... -->, <!-- showcase:
#   ... -->) marks the block with a word "fm:N" in its info string. The
#   other markers (a figure, a row of figures, a game, a replay, a stage,
#   the widget grid, the tabs, a folded section, a <picture>) become a
#   paragraph "FMZ..." that the hook html replaces. Another comment line
#   goes away;
# - fence: a live example, a synopsis, and a session of the shell;
# - html: the HTML of the markers, the tabs and the folded sections, the
#   window around a shot of an example, the placeholders of a heading,
#   and the list "On this page" of a platform page;
# - nav: the rail of the reference: each command in its area, after the
#   link All commands;
# - head: the scripts of a page;
# - files: the landing page with its live examples, and the redirects of
#   old page paths.
#
# It runs in a safe interpreter with the capability file of site.fm, so
# it reads the files of the ztk checkout with fm::read, fm::files, and
# fm::kind.

package require ztcl::json
package require ztcl::markdown

# The code of the options in each language (the blocks "Set and get"),
# which the pane of the search panel loads too.
namespace eval :: [fm::read docs/site/langopt.tcl]

namespace eval z {
    variable site https://beetlebug.org/ztk/
    variable repo https://github.com/beetlebugorg/ztk
    # The pages of commands that a link cmd:NAME of the reference goes
    # to, for a command with no entry (build-docs.py COMMAND_PAGES).
    variable commandPages {
        label widgets/basic/ frame widgets/basic/ checkbutton widgets/toggles/
        radiobutton widgets/toggles/ ttk::button widgets/ttk/ bind widgets/basic/
        ztk::mac::titlebar commands/mac/titlebar/
    }
    # The first example of each widget page of the reference in C, Zig,
    # Go, and Rust: a dict of slug, language, and HTML (z::langOptExamples).
    # The hook pages fills it, before the hook files writes it.
    variable paneLang {}
    variable paneOpts {}
    variable redirects {
        npm/ web/#install-from-npm
        release/ changelog/
        plan/ https://github.com/beetlebugorg/ztk/blob/main/docs/dev/plan.md
        tk-size/ https://github.com/beetlebugorg/ztk/blob/main/docs/dev/tk-size.md
        review/ https://github.com/beetlebugorg/ztk/blob/main/docs/dev/review.md
        tasks/ https://github.com/beetlebugorg/ztk/blob/main/docs/dev/tasks/README.md
        stage2-tasks/ https://github.com/beetlebugorg/ztk/blob/main/docs/dev/stage2-tasks/README.md
        toys/backspin/ toys/
        macos/ platforms/macos/
        linux/ platforms/linux/
        windows/ platforms/windows/
        ios/ platforms/ios/
        android/ platforms/android/
        mobile/ platforms/phones/
        commands/win/ commands/#windows
        commands/badge/ reference/ztk-badge/
        commands/toast/ reference/ztk-toast/
        commands/webview/ reference/ztk-webview/
        wasm-apps/ other-languages/
        wasm/abi/ other-languages/window-api/
        wasm/native/ other-languages/phone-api/
    }
    # The state of the build: the page of each source file, the pages of
    # the widget reference by title, the games, the sizes of the PNG
    # files, and the state of each page (its marks, its holes, and its
    # scripts).
    variable pageOf {}
    variable refPages {}
    variable toys {}
    variable sizes {}
    variable widgets {}
    variable pg {}
    # The script of the head of the landing page that applies the saved
    # color theme before the first paint, and kit/bb.js (style/head.html,
    # build-docs.py THEME_HEAD).
    variable themeHead {<script>(function(){var d=document.documentElement,t=null;d.classList.add("js");try{t=localStorage.getItem("beetlebug-theme")}catch(e){}if(t=="light"||t=="dark"){d.dataset.theme=t;var o=new MutationObserver(function(rs){rs.forEach(function(r){r.addedNodes.forEach(function(n){if(n.tagName=="SOURCE"&&/prefers-color-scheme/.test(n.media)){n.dataset.media=n.media;n.media=/dark/.test(n.media)==(t=="dark")?"all":"not all"}})})});o.observe(d,{childList:true,subtree:true});document.addEventListener("DOMContentLoaded",function(){o.disconnect()})}function f(e){var i=e.target;if(i.tagName!="IMG")return;var g=function(){i.classList.add("ready")};e.type=="load"&&i.decode?i.decode().then(g,g):g()}document.addEventListener("load",f,true);document.addEventListener("error",f,true)})()</script><script src="https://beetlebug.org/kit/menu.js" defer></script><script src="assets/kit/bb.js" defer></script>}
}

# The links of the sub-bar: the page, the name, and more attributes. The
# order is in docs/site/kit/links.tsv, and ztcl has the same file. A tab
# separates the name, the path in ztcl, the path in ztk, and the
# attributes. A path that starts with https: goes to the other site.
proc z::headerLinks {} {
    set out {}
    foreach line [split [fm::read docs/site/kit/links.tsv] \n] {
        if {$line eq "" || [string match #* $line]} continue
        lassign [split $line \t] name - href attr
        if {$href ne "-"} { lappend out $href $name [expr {$attr eq "" ? "" : " $attr"}] }
    }
    return $out
}

# The top bar of a page: bb-header.html of the beetlebug site kit
# (docs/site/kit/) with the links of the site, the link of the part of
# the page marked (Reference on a page of reference/, else Docs), and
# ztcl as the close site (build-docs.py header). It goes in the place of
# <header class="bb-top"></header> of style/page.html.
proc z::page {page html} {
    set p [dict get $page page]
    # Each page gets assets/tabs.js, which puts the language of the menu
    # in <html data-lang>: the pane of the search panel reads it, also on
    # the search page and on a page with no code and no menu.
    if {[string first assets/tabs.js $html] < 0 && [set i [string last </body> $html]] >= 0} {
        set html "[string range $html 0 [expr {$i - 1}]]<script src=\"[root $p]assets/tabs.js\" defer></script>\n[string range $html $i end]"
    }
    fillHeader $html [root $p] [section $p]
}

# The link of the sub-bar to mark on the page P: the link whose path is
# the longest start of P, as Widgets on a page of widgets/, or Docs.
proc z::section {p} {
    # The commands of the ztk module (commands/) are in the rail of the
    # reference.
    if {[string match commands/* $p]} { set p reference/ }
    set best Docs
    set len 0
    foreach {href name -} [headerLinks] {
        if {[string match https:* $href]} continue
        if {[string match $href* $p] && [string length $href] > $len} {
            set best $name
            set len [string length $href]
        }
    }
    return $best
}

# HTML with each <header class="bb-top">FORM</header> as the top bar, at
# the root ROOT of the site, with the link CURRENT marked and the search
# field FORM in the center of the top bar. A data-current="NAME" of the header, as in
# the landing page and the page of play/, names the link to mark there.
# A header with no FORM, on a page of the hook files, gets the field of
# fm::searchparts, and the page gets its lines of the <head>.
proc z::fillHeader {html root current} {
    set out ""
    set pos 0
    set parts ""
    foreach {m n f} [regexp -all -inline -indices {<header class="bb-top"(?: data-current="([^"]*)")?>(.*?)</header>} $html] {
        set mark [expr {[lindex $n 0] >= 0 ? [string range $html {*}$n] : $current}]
        set form [string range $html {*}$f]
        if {$form eq ""} {
            if {$parts eq ""} { set parts [fm::searchparts $root] }
            set form [dict get $parts form]
        }
        append out [string range $html $pos [expr {[lindex $m 0] - 1}]] [header $root $mark $form]
        set pos [expr {[lindex $m 1] + 1}]
    }
    set html $out[string range $html $pos end]
    if {$parts ne "" && [set at [string first "</head>" $html]] >= 0} {
        variable uaHead
        set ua [expr {[string first {name="ztk-ua"} $html] < 0 ? "$uaHead\n" : ""}]
        set html [string range $html 0 [expr {$at - 1}]][dict get $parts head]$ua[string range $html $at end]
    }
    return $html
}

# The user agent of the reader, for the look of the search panel
# (ztk::search::systemLook of docs/site/search-ext.tcl): the page only
# puts the text of the browser into a <meta>, and the Tcl reads it. The
# same lines are in style/head.html.
namespace eval z {
    variable uaHead {<meta name="ztk-ua" content=""><script>document.querySelector('meta[name="ztk-ua"]').content=navigator.userAgent+" touch="+(navigator.maxTouchPoints||0)</script>}
}

# The header at the root ROOT, with the link CURRENT of the sub-bar
# marked and the search field FORM in the center of the top bar.
proc z::header {root current {form ""}} {
    set links ""
    foreach {href name attr} [headerLinks] {
        if {![string match https:* $href]} { set href $root$href }
        append links "<a href=\"$href\"$attr[expr {$name eq $current ? { aria-current="page"} : ""}]>$name</a>"
    }
    set self {<a href="https://beetlebug.org/ztk/" aria-current="page"><span class="bb-glyph" aria-hidden="true">tk</span><span class="bb-name">ztk</span><small>Tk in Zig</small></a>}
    set header [string trim [fm::read docs/site/kit/bb-header.html]]
    string map [list {{{SEARCH}}} $form {{{REPO}}} [fm::repolink] {{{SELF}}} $self {{{HERE_URL}}} [expr {$root eq "" ? "./" : $root}] {{{GLYPH}}} tk {{{HERE_NAME}}} ztk \
        {{{LINKS}}} $links {{{SIBS}}} {<a class="bb-sib" href="https://beetlebug.org/ztcl/">ztcl</a>}] $header
}

proc z::esc {text} { string map {& &amp; < &lt; > &gt; \" &quot;} $text }
proc z::unesc {text} { string map {&lt; < &gt; > &quot; \" &#39; ' &amp; &} $text }

# The relative link from page FROM to page TO (build-docs.py rel).
proc z::rel {from to} {
    set a [lmap x [split [string trimright $from /] /] { if {$x eq ""} continue; set x }]
    set b [lmap x [split [string trimright $to /] /] { if {$x eq ""} continue; set x }]
    set n 0
    while {$n < [llength $a] && $n < [llength $b] && [lindex $a $n] eq [lindex $b $n]} { incr n }
    set parts [concat [lrepeat [expr {[llength $a] - $n}] ..] [lrange $b $n end]]
    if {![llength $parts]} { return ./ }
    return [join $parts /]/
}

# The link to the top of the site from PAGE: "" on the top page.
proc z::root {p} {
    set r [rel $p ""]
    expr {$r eq "./" ? "" : $r}
}

# The anchor of a heading (build-docs.py slug).
proc z::slug {text} {
    set t [string trim [regsub -all {[^\w\- ]} [string tolower $text] ""]]
    regsub -all { +} $t - t
    return $t
}

proc z::json {path} {
    if {[fm::kind $path] ne "file"} {
        error "$path is missing: run tools/site-prepare.tcl first"
    }
    ztcl::json parse [fm::read $path]
}

proc z::isfile {path} { expr {[fm::kind $path] eq "file"} }

# The path of HREF relative to the folder of the source file SRC, with
# "." and ".." resolved.
proc z::resolve {src href} {
    set i [string last / $src]
    set dir [expr {$i < 0 ? "" : [string range $src 0 [expr {$i - 1}]]}]
    set parts {}
    foreach x [split [expr {$dir eq "" ? $href : "$dir/$href"}] /] {
        if {$x eq ".."} { set parts [lrange $parts 0 end-1] } elseif {$x ne "." && $x ne ""} { lappend parts $x }
    }
    join $parts /
}

# The placeholders of a synopsis: each word in capitals is a <var>.
proc z::synopsis {text} {
    set out ""
    set at 0
    foreach m [regexp -all -inline -indices {\m[A-Z][A-Z0-9_]*(?:-[A-Z0-9_]+)*\M} $text] {
        lassign $m s e
        append out [esc [string range $text $at [expr {$s - 1}]]] "<var>[esc [string range $text $s $e]]</var>"
        set at [expr {$e + 1}]
    }
    return $out[esc [string range $text $at end]]
}

# The inline Markdown of TEXT as HTML, with no <p>.
proc z::inline {text} {
    regsub {^<p>(.*)</p>\n?$} [ztcl::markdown html $text] {\1}
}

# ---- pages

proc z::pages {list} {
    variable pageOf
    variable refPages
    variable toys
    variable sizes
    foreach p $list { dict set pageOf [dict get $p src] [dict get $p page] }
    # The sizes of the PNG files (tools/site-prepare.tcl).
    foreach line [split [fm::read zig-out/fm/sizes.txt] \n] {
        if {[llength $line] == 3} { dict set sizes [lindex $line 0] [lrange $line 1 2] }
    }
    # The games of docs/toys/NAME.tcl, in the order of their header.
    set games {}
    foreach f [fm::files docs/toys] {
        if {![regexp {^docs/toys/([^/]+)\.tcl$} $f -> stem]} { continue }
        set code [fm::read $f]
        set head [lindex [split [string map [list \n\n \x01] $code] \x01] 0]
        set meta [dict create]
        foreach {- k v} [regexp -all -inline -line {^# ([a-z]+): (.+)$} $head] { dict set meta $k $v }
        foreach key {title widget page pitch order} {
            if {![dict exists $meta $key]} { error "$f: the header has no line \"# $key: ...\"" }
        }
        dict set meta name toy-$stem
        dict set meta code $code
        dict set meta design docs/games/$stem/README.md
        lappend games $meta
    }
    set toys [lsort -command [list apply {{a b} { expr {[dict get $a order] - [dict get $b order]} }}] $games]
    # A step of a game tutorial (toys/GAME/STEP/) shows in the menu only
    # on the pages of its game.
    set out [lmap p $list {
        if {[regexp {^(toys/[a-z]+/)[a-z-]+/$} [dict get $p page] -> game]} { dict set p within $game }
        set p
    }]
    # A page for each release of CHANGELOG.md (changelog/VERSION/), and
    # the list of all the releases (changelog/all/), after the page of the
    # changelog. They are not in the menu: a project with hundreds of
    # releases keeps one entry, Changelog.
    set at [lsearch -exact [lmap p $out { dict get $p src }] CHANGELOG.md]
    if {$at >= 0} {
        set cl [lindex $out $at]
        set add [list [dict create src CHANGELOG.md page changelog/all/ group [dict get $cl group] label "All releases" menu 0]]
        foreach v [releases [fm::read CHANGELOG.md]] {
            lappend add [dict create src CHANGELOG.md page changelog/[lindex $v 0]/ group [dict get $cl group] \
                label [lindex $v 0] menu 0]
        }
        set out [linsert $out [expr {$at + 1}] {*}$add]
    }
    # The references.
    lappend out [dict create src docs/references/README.md page references/ group References label "All references"]
    dict set pageOf docs/references/README.md references/
    foreach f [fm::files docs/references] {
        if {![regexp {^docs/references/([^/]+)\.md$} $f -> stem] || $stem eq "README"} { continue }
        set title [string trimleft [lindex [split [fm::read $f] \n] 0] "# "]
        lappend out [dict create src $f page references/$stem/ group References label $title]
        dict set pageOf $f references/$stem/
    }
    # The pages of the widget reference.
    set ref [json zig-out/fm/pages.json]
    variable refDesc
    foreach p $ref {
        dict set refPages [dict get $p title] [dict get $p page]
        dict set refDesc [dict get $p page] [dict get $p description]
    }
    foreach p $ref {
        set at [dict get $p page]
        set body [dict get $p body]
        set new ""
        set pos 0
        foreach {m t} [regexp -all -inline -indices {href="refdoc:([^"]*)"} $body] {
            append new [string range $body $pos [expr {[lindex $m 0] - 1}]]
            append new "href=\"[esc [reflink [unesc [string range $body {*}$t]] $at]]\""
            set pos [expr {[lindex $m 1] + 1}]
        }
        append new [string range $body $pos end]
        # The search: a command or a subcommand of the group Reference,
        # with the first line of its usage (build-docs.py search_index).
        set usage ""
        if {[regexp {<pre class="ref-syn"><code>(.*?)</code></pre>} $body -> syn]} {
            set usage [string trim [unesc [regsub -all {<[^>]*>} [lindex [split $syn \n] 0] ""]]]
        }
        set extra [list entry [expr {[regexp -all / $at] == 2 ? "command" : "subcommand"}] kind Reference]
        if {$usage ne ""} { lappend extra usage $usage }
        lappend out [dict create src "" page $at group "Command reference" label [dict get $p title] \
            title [dict get $p title] description [dict get $p description] \
            head [dict get $p head] body [langs $at [looks [sheet [dict get $p title] $new $at] $at]] menu 0 open 1 {*}$extra]
    }
    # The pages of docs/commands/ go in the rail of the reference, not in
    # a group of their own (build-docs.py nav, ztk#1214).
    set extra {}
    # The order of the pages of pages.fm, for the pager of a page that is
    # not in the menu.
    variable listOrder {}
    foreach p $list { lappend listOrder [dict get $p page] [dict get $p label] }
    set out [lmap p $out {
        set g [expr {[dict exists $p group] ? [dict get $p group] : ""}]
        if {$g eq "Commands" || [string match Commands/* $g]} {
            dict set p menu 0
            if {[string match Commands/* $g]} { lappend extra [dict get $p label] [dict get $p page] [string range $g 9 end] }
            variable cmdPages
            dict set cmdPages [dict get $p page] 1
        }
        set p
    }]
    rail $ref $extra
    # The pages of the reference: the link to the guide page, the links
    # to the contact sheets, and the pager (build-docs.py ref_index and
    # ref_pager).
    variable refGuides
    variable refSeq {}
    variable rail
    set subs {}
    foreach p $ref { lappend subs [dict get $p page] [dict get $p title] }
    foreach {area title top} $rail {
        if {![string match reference/* $top]} { continue }
        lappend refSeq $top $title
        foreach {page t} $subs {
            if {$page ne $top && [string match $top* $page]} { lappend refSeq $page $t }
        }
    }
    set guideOf {}
    foreach {guide names} $refGuides {
        foreach n $names {
            if {![dict exists $refPages $n]} { error "refGuides: $guide: no page of docs/reference/ for $n" }
            dict set guideOf [dict get $refPages $n] $guide
        }
    }
    set labelOf {}
    foreach p $out { if {[dict exists $p label]} { dict set labelOf [dict get $p page] [dict get $p label] } }
    set out [lmap p $out {
        set at [dict get $p page]
        if {[dict exists $p body] && [dict get $p src] eq ""} {
            set body [dict get $p body]
            foreach {opt sheet} {-relief reliefs -cursor cursors} {
                if {[regexp -indices "<h3 id=\"$opt\">.*?</h3><p class=\"ref-lead\">.*?</p>" $body m]} {
                    set e [lindex $m 1]
                    set body [string range $body 0 $e]<p\ class=\"ref-links\">Each\ value\ side\ by\ side:\ <a\ href=\"[rel $at sheets/$sheet/]\">the\ contact\ sheet\ of\ the\ $sheet</a></p>[string range $body [expr {$e + 1}] end]
                }
            }
            if {[dict exists $guideOf $at]} {
                set g [dict get $guideOf $at]
                set link "<p class=\"ref-links\">Guide: <a href=\"[rel $at $g]\">[esc [dict get $labelOf $g]]</a></p>"
                # After the contact sheet, which stays right below the h1.
                set sh [string first {<ul class="ztk-sheet"} $body]
                if {$sh >= 0} {
                    set e [expr {[string first </ul> $body $sh] + 5}]
                    set body [string range $body 0 [expr {$e - 1}]]$link[string range $body $e end]
                } else {
                    set body [afterH1 $body $link]
                }
            }
            if {[dict exists $refSeq $at]} { append body [refPager $at] }
            dict set p body $body
        }
        set p
    }]
    return $out
}

# BODY with TEXT after its first </h1>, or at its start.
proc z::afterH1 {body text} {
    set at [string first </h1> $body]
    if {$at < 0} { return $text$body }
    incr at 5
    return [string range $body 0 [expr {$at - 1}]]\n$text[string range $body $at end]
}

# The previous and the next page of the reference in the order of the
# rail (each command, then its subcommands), and the index.
proc z::refPager {at} {
    variable refSeq
    set pages [dict keys $refSeq]
    set i [lsearch -exact $pages $at]
    set out ""
    if {$i > 0} {
        set o [lindex $pages [expr {$i - 1}]]
        append out "<a class=\"prev\" href=\"[rel $at $o]\"><span>Previous</span>[esc [dict get $refSeq $o]]</a>"
    }
    if {$i + 1 < [llength $pages]} {
        set o [lindex $pages [expr {$i + 1}]]
        append out "<a class=\"next\" href=\"[rel $at $o]\"><span>Next</span>[esc [dict get $refSeq $o]]</a>"
    }
    append out "<a class=\"up\" href=\"[rel $at reference/]\"><span>Index</span>All commands</a>"
    return "<nav class=\"pager\" aria-label=\"Pages\">$out</nav>"
}

# The index page reference/: the list of the commands in the areas of the
# rail, with the summary of each, and a filter field (build-docs.py
# ref_index). A guide page of refGuides gets the links to the pages of
# its commands below its title.
proc z::refHtml {at body} {
    variable rail
    variable refAreas
    variable refGuides
    variable refPages
    variable refDesc
    if {[dict exists $refGuides $at]} {
        set links {}
        foreach n [dict get $refGuides $at] {
            lappend links "<a href=\"[rel $at [dict get $refPages $n]]\"><code>[esc $n]</code></a>"
        }
        return [afterH1 $body "<p class=\"ref-links\">Command reference: [join $links {, }]</p>"]
    }
    variable cmdPages
    variable listOrder
    if {[dict exists $cmdPages $at]} {
        # A page of docs/commands/ is not in the menu, so Flight Manual
        # gives it no pager: the pager of build-docs.py, in the order of
        # pages.fm.
        set pages [dict keys $listOrder]
        set i [lsearch -exact $pages $at]
        set out ""
        if {$i > 0} {
            set o [lindex $pages [expr {$i - 1}]]
            append out "<a class=\"prev\" href=\"[rel $at $o]\"><span>Previous</span>[esc [dict get $listOrder $o]]</a>"
        }
        if {$i + 1 < [llength $pages]} {
            set o [lindex $pages [expr {$i + 1}]]
            append out "<a class=\"next\" href=\"[rel $at $o]\"><span>Next</span>[esc [dict get $listOrder $o]]</a>"
        }
        return "$body<nav class=\"pager\" aria-label=\"Pages\">$out</nav>"
    }
    if {$at ne "reference/"} { return $body }
    set summary {}
    foreach {- name text} [regexp -all -inline -line {^- \[`([^`]+)`\]\([^)]+\)[^:]*: (.+)$} [fm::read docs/commands/README.md]] {
        dict set summary $name [string trim $text]
    }
    set titles [dict merge $refAreas {platform "Platform commands"}]
    set areas {}
    foreach {area title top} $rail {
        set text [expr {[dict exists $refDesc $top] ? [dict get $refDesc $top] : [dict exists $summary $title] ? [dict get $summary $title] : ""}]
        dict lappend areas $area [list [string tolower $title] $title $top $text]
    }
    set sections ""
    foreach area [dict keys $titles] {
        if {![dict exists $areas $area]} { continue }
        set rows ""
        foreach e [lsort -index 0 [dict get $areas $area]] {
            lassign $e key title top text
            append rows "<li data-name=\"[esc $key]\"><a href=\"[rel reference/ $top]\"><code>[esc $title]</code></a> [esc $text]</li>"
        }
        append sections "<section class=\"ref-area\"><h2 id=\"$area\">[esc [dict get $titles $area]]</h2><ul class=\"ref-list\">$rows</ul></section>"
    }
    # The field of the index is a field of the search panel of Flight
    # Manual with the filter command: (data-fm-filter): the same engine,
    # and it hides the rows of the list that are not results.
    append body {<form class="search fm-search fm-local" role="search" action="../search/" method="get"><label class="visually-hidden" for="ref-q">Find a command</label><input id="ref-q" type="search" name="q" placeholder="Find a command: grid, ttk::entry, wm" autocomplete="off" spellcheck="false" data-fm-pills="command:" data-fm-filter=".ref-list li" data-fm-group=".ref-area" data-fm-none=".ref-none"></form><p class="ref-none" hidden>No command matches.</p>} $sections
    return $body
}

# The areas of the reference, in the order of `setting areas` of
# docs/reference/_settings.tcl, with their titles (build-docs.py
# REF_AREAS).
namespace eval z {
    variable refAreas {
        windows "Windows and toplevels" widgets Widgets ttk "Themed widgets"
        geometry "Geometry managers" canvas Canvas text Text images Images
        events "Events and bindings" styles "Fonts, options, and styles"
        dialogs Dialogs system "Platform and system" ztk "The ztk module"
    }
    # The rail of the reference: a list of the area, the title, and the
    # page of each command, in the order of the rail.
    variable rail {}
    # The description of each page of the widget reference, by page.
    variable refDesc {}
    # The pages of docs/commands/, which are not in the menu.
    variable cmdPages {}
    # The guide page of each command of docs/reference/ (build-docs.py
    # REF_GUIDES): the guide links to the reference pages of its
    # commands, and each of those pages links back.
    variable refGuides {
        widgets/basic/ {frame label button labelframe message toplevel bell destroy}
        widgets/toggles/ {checkbutton radiobutton}
        widgets/entry/ {entry spinbox clipboard}
        widgets/range/ {scale scrollbar}
        widgets/listbox/ {listbox}
        widgets/canvas/ {canvas image}
        widgets/text/ {text selection}
        widgets/tree/ {ttk::treeview}
        widgets/panes/ {panedwindow ttk::panedwindow ttk::notebook}
        widgets/dialogs/ {tk_messageBox tk_getOpenFile tk_getSaveFile tk_chooseDirectory tk_chooseColor}
        widgets/menus/ {menu menubutton ttk::menubutton tk_popup}
        widgets/ttk/ {ttk::button ttk::checkbutton ttk::radiobutton ttk::label ttk::frame ttk::labelframe
            ttk::entry ttk::combobox ttk::spinbox ttk::scale ttk::scrollbar ttk::progressbar ttk::separator ttk::sizegrip}
        widgets/geometry/ {pack grid place}
        stylesheet/ {ttk::style option font}
        game-loop/ {ztk::game}
    }
}

# The rail of the reference (build-docs.py nav): each top page of the
# widget reference REF in its area, then the commands of docs/commands/
# (EXTRA: the label, the page, and the section of pages.fm). flex goes in
# the area of the geometry managers and the commands of the ztk module in
# theirs; the commands of one platform go in the list "Platform commands",
# area "platform". Each area is sorted by name.
proc z::rail {ref extra} {
    variable refAreas
    variable rail
    set keys [dict keys $refAreas]
    set setting ""
    regexp -line {^setting areas \{([^\}]*)\}} [fm::read docs/reference/_settings.tcl] -> setting
    if {$setting ne $keys} { error "docs/reference/_settings.tcl: the setting areas must be: $keys" }
    set areaOf {}
    foreach f [fm::files docs/reference] {
        if {![string match *.tcl $f] || [string match */_settings.tcl $f]} { continue }
        set text [fm::read $f]
        if {[regexp -line {^\w+ (\S+) \{$} $text -> name] && [regexp -line {^    area (\S+)$} $text -> area]} {
            dict set areaOf $name $area
        }
    }
    set items {}
    set have {}
    foreach p $ref {
        set page [dict get $p page]
        if {![regexp {^reference/[^/]+/$} $page]} { continue }
        set title [dict get $p title]
        if {![dict exists $areaOf $title]} { error "reference: no area for $title" }
        lappend items [list [lsearch $keys [dict get $areaOf $title]] [string tolower $title] $title $page]
        lappend have $title
    }
    set platform {}
    foreach {label page section} $extra {
        if {$label in $have} { continue }
        switch -- $section {
            "Geometry managers" { lappend items [list [lsearch $keys geometry] [string tolower $label] $label $page] }
            "The ztk module" { lappend items [list [lsearch $keys ztk] [string tolower $label] $label $page] }
            default { lappend platform [list [string tolower $label] $label $page] }
        }
    }
    set rail {}
    foreach i [lsort -integer -index 0 [lsort -index 1 $items]] {
        lassign $i n - title page
        lappend rail [lindex $keys $n] $title $page
    }
    foreach i [lsort -index 0 $platform] {
        lassign $i - title page
        lappend rail platform $title $page
    }
}

# The namespaces whose commands keep their full names in the rail.
namespace eval z { variable nsFlat {ztk tk} }

# The commands of an area as a tree of their namespaces: a namespace with
# two or more commands below it is a group that shows its name once, and
# each command in it shows only its last name. ztcl::train::bpe and
# ztcl::train::model go in the group ztcl::train as "bpe" and "model";
# web::call goes in the group web, and web::usb::open in the group
# web::usb inside it. A namespace of nsFlat is no group: its commands,
# such as ztk::chart or ttk::button, keep their full names. The full name stays in the
# title of each link, and a group is open when it has the command of the
# page. In a group, its own commands come before its namespaces.
proc z::nestNs {items} {
    set rows {}
    foreach line [split [string trimright $items \n] \n] {
        if {![regexp {^<li><a class="cmd" href="([^"]*)"([^>]*)>(.*)</a></li>$} $line -> href mark title]} {
            lappend rows [list "" $line]
            continue
        }
        lappend rows [list [z::unesc $title] $href $mark $line]
    }
    return [z::nestRows $rows ""]
}

# The rows below the namespace NS, in their order. A row is {} LINE for a
# line that is no command, else NAME HREF MARK LINE.
proc z::nestRows {rows ns} {
    set out ""
    # In a group, its own commands come first, then its namespaces.
    set subs ""
    set n [llength $rows]
    set i 0
    while {$i < $n} {
        set row [lindex $rows $i]
        set name [lindex $row 0]
        set child [z::nsBelow $name $ns]
        if {$child ne ""} {
            set j $i
            while {$j < $n && [z::nsBelow [lindex $rows $j 0] $ns] eq $child} { incr j }
        }
        if {$child eq "" || $j - $i < 2} {
            if {$name eq ""} {
                append out [lindex $row 1] \n
            } elseif {$ns eq ""} {
                append out [lindex $row 3] \n
            } else {
                lassign $row name href mark
                append out "<li><a class=\"cmd\" href=\"$href\" title=\"[z::esc $name]\"$mark>[z::esc [z::nsTail $name $ns]]</a></li>\n"
            }
            incr i
            continue
        }
        set group [lrange $rows $i [expr {$j - 1}]]
        set open 0
        foreach r $group { if {[lindex $r 2] ne ""} { set open 1 } }
        set inner [z::nestRows $group $child]
        # A namespace of nsFlat is the top of many commands: no group.
        if {$child in $::z::nsFlat} {
            append out [z::nestRows $group "$child:flat"]
        } else {
            append [expr {$ns eq "" ? "out" : "subs"}] "<li><details class=\"cmd-ns\"[expr {$open ? " open" : ""}]><summary>[z::esc [z::nsTail $child $ns]]</summary><ul>\n$inner</ul></details></li>\n"
        }
        set i $j
    }
    return $out$subs
}

# The namespace one level below NS that has the command NAME, or "" when
# NAME is a command of NS itself. NS "TOP:flat" is the namespace TOP of
# nsFlat, whose commands keep their full names.
proc z::nsBelow {name ns} {
    if {$name eq ""} { return "" }
    set q [namespace qualifiers $name]
    if {[string match *:flat $ns]} {
        set top [string range $ns 0 end-5]
        if {$q eq $top} { return "" }
        if {![string match ${top}::* $name]} { return "" }
        set rest [string range $name [string length ${top}::] end]
        return ${top}::[lindex [split [string map {:: \x01} $rest] \x01] 0]
    }
    if {$q eq $ns} { return "" }
    if {$ns eq ""} { return [lindex [split [string map {:: \x01} $name] \x01] 0] }
    if {![string match ${ns}::* $name]} { return "" }
    set rest [string range $name [string length ${ns}::] end]
    return ${ns}::[lindex [split [string map {:: \x01} $rest] \x01] 0]
}

# The name below NS that the rail shows: the full name in a namespace of
# nsFlat, else the part after NS.
proc z::nsTail {name ns} {
    if {$ns eq "" || [string match *:flat $ns]} { return $name }
    return [string range $name [string length ${ns}::] end]
}

# The menu of a page: the rail of the reference after the link to
# reference/ (All commands), one folding group for each area, open on a
# page of the area. The current command is marked.
proc z::nav {page nav} {
    variable rail
    variable refAreas
    set p [dict get $page page]
    set titles [dict merge $refAreas {platform "Platform commands"}]
    set out ""
    set last ""
    set open ""
    foreach {area title top} $rail {
        if {$top eq $p || [string match $top* $p]} { set open $area }
    }
    set items ""
    foreach {area title top} $rail {
        if {$area ne $last} {
            if {$last ne ""} { append out "[z::nestNs $items]</ul></details></li>\n" }
            append out "<li><details class=\"cmd-area\"[expr {$area eq $open ? " open" : ""}]><summary>[esc [dict get $titles $area]]</summary><ul>\n"
            set last $area
            set items ""
        }
        set mark [expr {$top eq $p ? { aria-current="page"} : [string match $top* $p] ? { aria-current="true"} : ""}]
        append items "<li><a class=\"cmd\" href=\"[rel $p $top]\"$mark>[esc $title]</a></li>\n"
    }
    if {$last ne ""} { append out "[z::nestNs $items]</ul></details></li>\n" }
    set link ">All commands</a></li>\n"
    set at [string first $link $nav]
    if {$at < 0} { return $nav }
    incr at [string length $link]
    set nav [string range $nav 0 [expr {$at - 1}]]$out[string range $nav $at end]
    # A page of the rail out of reference/, such as commands/terminal/,
    # is in another group of the menu: the group of the rail opens too.
    if {$open ne ""} {
        set nav [string map {"<details><summary>Command reference</summary>" "<details open><summary>Command reference</summary>"} $nav]
    }
    return $nav
}

# The href of a link of a page of the widget reference (build-docs.py
# ref_link).
proc z::reflink {target at} {
    variable refPages
    variable commandPages
    variable pageOf
    if {[regexp {^[a-z][a-z0-9+.-]*:} $target] && ![string match cmd:* $target]} { return $target }
    set frag ""
    set path $target
    regexp {^([^#]*)#(.*)$} $target -> path frag
    if {[string match cmd:* $path]} {
        set name [string range $path 4 end]
        if {[dict exists $refPages $name]} {
            set other [dict get $refPages $name]
        } elseif {[dict exists $commandPages $name]} {
            set other [dict get $commandPages $name]
        } elseif {[dict exists $commandPages [lindex $name 0]]} {
            set other [dict get $commandPages [lindex $name 0]]
        } else {
            error "$at: a link to a command with no page: $name"
        }
    } else {
        set other $path
    }
    return "[rel $at $other][expr {$frag eq "" ? "" : "#$frag"}]"
}

# Each refdoc-look: picture of a page of the widget reference: its path
# in assets/looks/, and its width and height in CSS pixels (half the
# pixels of the picture).
proc z::looks {body at} {
    variable sizes
    set root [root $at]assets/looks/
    set out ""
    set pos 0
    foreach {m t} [regexp -all -inline -indices {<img src="refdoc-look:([^"]*)" } $body] {
        set name [unesc [string range $body {*}$t]]
        set key zig-out/fm/looks/$name
        if {![dict exists $sizes $key]} { error "reference $at: no picture $name" }
        lassign [dict get $sizes $key] w h
        append out [string range $body $pos [expr {[lindex $m 0] - 1}]]
        append out "<img src=\"[esc $root$name]\" width=\"[expr {$w / 2}]\" height=\"[expr {$h / 2}]\" loading=\"lazy\" "
        set pos [expr {[lindex $m 1] + 1}]
    }
    append out [string range $body $pos end]
    string map [list {srcset="refdoc-look:} "srcset=\"[esc $root]"] $out
}

# The contact sheet of a page of the widget reference: a row of small
# pictures right below the <h1>, so it shows in the first screen. The
# first picture is the sample of the page (docs/samples/SLUG.tcl of ztk,
# drawn by tools/samples.tcl) in the default look, Ember, which is the
# same on each desktop. The picture follows the scheme of the page.
# A phone gets its own picture only when the widgets there have another
# size (the touch sizes of Ember): `differs` compares the boxes of the
# two looks in logical pixels. Then up to five states of the widget (or
# values of -state), from the pictures of the reference. Each picture
# links to its full size.
# The summary of the page (<p class="ref-lead">) follows the sheet. A
# page with no sample gets no sheet.
# The cells that start live on a page: "all", each live cell when the
# sheet comes near the view; "one", the first cell in the color scheme of
# the page; or "run", each cell at its button Run. The picture stays with
# no script or no WebAssembly.
namespace eval z { variable sheetMode all }

proc z::sheet {title body at} {
    variable sizes
    variable lookList
    set slug [lindex [split [string trim $at /] /] end]
    if {[llength [split [string trim $at /] /]] != 2} { return $body }
    if {![dict exists $sizes zig-out/fm/samples/$slug/linux-light.png]} { return $body }
    if {![info exists lookList]} {
        set lookList {}
        if {[fm::kind zig-out/fm/looks.txt] eq "file"} {
            set lookList [split [string trim [fm::read zig-out/fm/looks.txt]] \n]
        }
    }
    variable sampleBoxes
    if {![info exists sampleBoxes]} {
        set sampleBoxes {}
        if {[fm::kind zig-out/fm/boxes.txt] eq "file"} {
            foreach line [split [string trim [fm::read zig-out/fm/boxes.txt]] \n] {
                dict set sampleBoxes [lindex $line 0] [lrange $line 1 4]
            }
        }
    }
    set states {}
    set other {}
    set colors {}
    foreach item $lookList {
        if {[dict get $item widget] ne $title} { continue }
        set file [dict get $item file]
        if {[string match */states-0-* $file]} {
            lappend states $file [dict get $item value]
        } elseif {[string match */state-0-* $file]} {
            lappend other $file [dict get $item value]
        }
        if {[string match */style-0-* $file]} {
            lappend colors $file [dict get $item value]
        }
    }
    if {![llength $states]} { set states $other }
    set top [root $at]assets/
    # The sample script runs live in the cells of Linux and of the phone
    # (sheet.js), except a dialog, which opens its own window. The web
    # build has no look of Windows or macOS, so those cells stay pictures.
    set script ""
    set size 280x180
    if {[fm::kind docs/samples/$slug.tcl] eq "file"} {
        set script [fm::read docs/samples/$slug.tcl]
        regexp -line {^# size: (\d+x\d+)$} $script -> size
        if {[regexp -line {^# dialog: 1$} $script]} { set script "" }
    }
    set cells {}
    set looks {linux Sample}
    # One sample: the page shows the widget one time, then its states and
    # its colors.
    foreach {look caption} $looks {
        set light samples/$slug/$look-light.png
        set dark samples/$slug/$look-dark.png
        set name [dict get {linux "the default look" mobile "a phone"} $look]
        set alt "A sample of $title in $name."
        set box [expr {[dict exists $sampleBoxes $slug/$look] ? [dict get $sampleBoxes $slug/$look] : {}}]
        set live {}
        if {$script ne ""} {
            set live [list $size "" [expr {$look eq "mobile"}]]
        }
        append cells [sheetCell $top $light $dark $alt $caption [expr {$look eq "mobile" ? 3 : 2}] $box $live 224 112]
    }
    foreach {file value} [lrange $states 0 9] {
        set caption [expr {$value eq "" ? "normal" : $value}]
        set alt "$title in the state $caption."
        append cells [sheetCell $top looks/$file-light.png looks/$file-dark.png $alt $caption 2]
    }
    # The colors: the looks of the option -style, such as Primary.TButton
    # (green) and Danger.TButton (red), each named by its color class.
    # The colors start a row of their own.
    if {[llength $colors]} { append cells "<li class=\"break\" aria-hidden=\"true\"></li>" }
    foreach {file value} [lrange $colors 0 9] {
        set caption [expr {[regexp {^([A-Za-z]+)\.} $value -> c] ? [string tolower $c] : "default"}]
        set alt "$title with the style $value."
        append cells [sheetCell $top looks/$file-light.png looks/$file-dark.png $alt $caption 2]
    }
    variable sheetMode
    if {$script ne ""} {
        set id ztk-sample-$slug
        set sheet "<ul class=\"ztk-sheet\" aria-label=\"Samples of [esc $title]\" data-sample=\"$id\" data-mode=\"$sheetMode\">$cells</ul>"
        append sheet "<script type=\"text/x-tcl\" id=\"$id\">[string map {</ <\/} $script]</script>"
        append sheet "<script type=\"module\" src=\"${top}sheet.js\"></script>"
    } else {
        set sheet "<ul class=\"ztk-sheet\" aria-label=\"Samples of [esc $title]\">$cells</ul>"
    }
    set at [string first </h1> $body]
    if {$at < 0} { return $body }
    incr at 5
    return [string range $body 0 [expr {$at - 1}]]$sheet[string range $body $at end]
}

# True when the sample of SLUG has another size on a phone: the boxes of
# the widgets (zig-out/fm/boxes.txt) of the looks linux (scale 2) and
# mobile (scale 3) differ by more than 2 logical pixels.
proc z::differs {boxes slug} {
    if {![dict exists $boxes $slug/linux] || ![dict exists $boxes $slug/mobile]} { return 0 }
    lassign [dict get $boxes $slug/linux] a0 b0 a1 b1
    lassign [dict get $boxes $slug/mobile] c0 d0 c1 d1
    expr {abs(($a1 - $a0) / 2.0 - ($c1 - $c0) / 3.0) > 2 || abs(($b1 - $b0) / 2.0 - ($d1 - $d0) / 3.0) > 2}
}

# The size of one logical pixel in CSS pixels, from K: 1 when K is 0.8 or
# more, else 1/2 when K is 0.4 or more, else K.
proc z::snap {k} {
    expr {$k >= 0.8 ? 1.0 : ($k >= 0.4 ? 0.5 : $k)}
}

# One picture of a contact sheet: a link to FILE at its full size, with a
# small picture of at most 112 by 56 CSS pixels, and its caption. DARK,
# when it is given, is the picture for the dark scheme. SCALE is the
# scale of the picture: 3 for a phone, else 2. BOX, when it is given, is
# the box of the widgets in the picture (x0 y0 x1 y1 in its pixels, from
# zig-out/fm/boxes.txt of tools/samples.tcl): the small picture shows
# only the box, at the size that fills the thumbnail.
proc z::sheetCell {top file dark alt caption scale {box {}} {live {}} {mw 112} {mh 56}} {
    variable sizes
    lassign [dict get $sizes zig-out/fm/$file] w h
    if {[llength $box] != 4} { set box [list 0 0 $w $h] }
    lassign $box x0 y0 x1 y1
    # The factor from pixels of the picture to CSS pixels: the box fills
    # 112 by 56, and a pixel of the picture is one CSS pixel at most.
    set g [expr {min(1.0, double($mw) / ($x1 - $x0), double($mh) / ($y1 - $y0))}]
    # One logical pixel of the window is 1 or 1/2 CSS pixel, never a
    # fraction such as 0.97: a picture of scale 2 drawn at such a size
    # loses a line of 2 pixels, such as the right border of a button (the
    # owner, 2026-12-09). A box a little too large for the cell keeps the
    # factor 1 and makes the cell larger.
    set g [expr {[snap [expr {$g * $scale}]] / double($scale)}]
    set cw [expr {max(1, round(($x1 - $x0) * $g))}]
    set ch [expr {max(1, round(($y1 - $y0) * $g))}]
    if {$box eq [list 0 0 $w $h]} {
        set g [expr {min(1.0, double($mw) / ($w / double($scale)), double($mh) / ($h / double($scale)))}]
        set g [snap $g]
        set cw [expr {max(1, round($w / double($scale) * $g))}]
        set ch [expr {max(1, round($h / double($scale) * $g))}]
        set img "<img src=\"[esc $top$file]\" width=\"$cw\" height=\"$ch\" alt=\"[esc $alt]\">"
        set class ""
        set x 0
        set y 0
        set k $g
    } else {
        set iw [expr {round($w * $g)}]
        set ih [expr {round($h * $g)}]
        set style "width: ${iw}px; height: ${ih}px; margin: -[expr {round($y0 * $g)}]px 0 0 -[expr {round($x0 * $g)}]px"
        set img "<img src=\"[esc $top$file]\" width=\"$iw\" height=\"$ih\" style=\"$style\" alt=\"[esc $alt]\">"
        set class " class=\"crop\" style=\"width: ${cw}px; height: ${ch}px\""
        set x [expr {round($x0 * $g)}]
        set y [expr {round($y0 * $g)}]
        set k [expr {$g * $scale}]
    }
    # A live cell (sheet.js): the size of the window, the theme, the touch
    # screen, and the place and the CSS size of one logical pixel of the
    # window over the picture.
    set data ""
    if {[llength $live]} {
        lassign $live size theme touch
        set data " data-live data-size=\"$size\" data-theme=\"$theme\" data-touch=\"$touch\" data-x=\"$x\" data-y=\"$y\" data-k=\"[format %.4f $k]\""
        if {$class eq ""} { set class " class=\"whole\"" }
    }
    if {$dark ne ""} {
        set img "<picture><source srcset=\"[esc $top$dark]\" media=\"(prefers-color-scheme: dark)\">$img</picture>"
    }
    # A live cell with the mode "run" has a button Run: the sample starts
    # in place of the picture, and the widgets take the pointer and the keys.
    variable sheetMode
    set run [expr {[llength $live] && $sheetMode eq "run" ? "<button type=\"button\" class=\"ztk-run\" aria-label=\"Run the sample: [esc $caption]\">Run</button>" : ""}]
    set big [expr {$mw > 112 ? " class=\"big\"" : ""}]
    # The <a> has no href: a click on a sample leaves the reader on the
    # page, and a live sample takes the click itself.
    return "<li$data$big><a$class>$img</a><span>[esc $caption]</span>$run</li>"
}

# ---- source

# The blocks of TEXT in order: kind, start, end (not in the block),
# attributes, and the text of a heading.
proc z::blocks {text} {
    set blocks {}
    set open ""
    foreach ev [ztcl::markdown events $text] {
        switch -- [lindex $ev 0] {
            enter {
                lassign $ev - kind s e attrs
                if {$kind in {html code heading paragraph table quote list rule}} {
                    lappend blocks [list $kind $s $e $attrs ""]
                    set open $kind
                } else {
                    set open ""
                }
            }
            text {
                if {$open eq "heading" && [llength $blocks]} {
                    set b [lindex $blocks end]
                    set t [expr {[llength $ev] > 3 ? [lindex $ev 3] : [string range $text [lindex $ev 1] [expr {[lindex $ev 2] - 1}]]}]
                    lset blocks end 4 "[lindex $b 4]$t"
                }
            }
            exit { set open "" }
        }
    }
    return $blocks
}

# The text of a code block, as ztcl::markdown reads it.
proc z::codetext {text s e} {
    set block [string range $text $s [expr {$e - 1}]]
    foreach ev [ztcl::markdown events $block] {
        if {[lindex $ev 0] eq "text"} {
            if {[llength $ev] > 3} { return [lindex $ev 3] }
            return [string range $block [lindex $ev 1] [expr {[lindex $ev 2] - 1}]]
        }
    }
    return ""
}

# A hole of the page P: the paragraph that the hook html replaces with
# HTML. Gives the Markdown text of the paragraph.
proc z::hole {p html} {
    variable pg
    set n [llength [dict get $pg $p holes]]
    dict set pg $p holes [linsert [dict get $pg $p holes] end $html]
    return "\n\nFMZHOLE$n\n\n"
}

# The entries of changes/ that no release has moved yet, at the end of
# the section "## Unreleased" of CHANGELOG.md (tools/changelog.tcl). They
# go in groups by area (z::area), one <details> for each area, sorted by
# name. The entries of a group are newest first, by the time of the file
# in zig-out/fm/changes.tsv (tools/site-prepare.tcl). The HTML of the
# groups goes in holes: z::clHoles has it, and the text has the markers
# FMZCLH0, FMZCLH1, and so on. The files of a release folder, such as
# changes/1.0.0-beta.14/, are in CHANGELOG.md already.
proc z::changelog {text} {
    variable clHoles
    set clHoles {}
    set times {}
    variable shows
    set shows {}
    if {[fm::kind zig-out/fm/changes.tsv] eq "file"} {
        foreach line [split [fm::read zig-out/fm/changes.tsv] \n] {
            lassign [split $line \t] n t show
            if {$n ne "" && $t ne ""} { dict set times $n $t; dict set shows $t $show }
        }
    }
    set entries {}
    foreach f [fm::files changes] {
        set parts [split $f /]
        if {[llength $parts] != 2} { continue }
        set name [lindex $parts end]
        if {$name eq "README.md" || ![string match *.md $name]} { continue }
        set t [string trim [fm::read $f]]
        if {$t eq ""} { continue }
        set n [expr {[regexp {^(\d+)} $name -> d] ? [scan $d %d] : 1 << 30}]
        set time [expr {[dict exists $times $name] ? [dict get $times $name] : ""}]
        lappend entries [list $time $n $name [string trim [regsub -all -line {^<!--[ ]*area:[^>]*-->\n?} $t {}]] [area $t]]
    }
    if {![llength $entries]} { return $text }
    # Newest first: by time, then by number, then by name.
    set entries [lsort -decreasing -command z::newer $entries]
    set groups {}
    foreach e $entries { dict lappend groups [lindex $e 4] $e }
    set add ""
    set first 1
    foreach area [lsort -dictionary [dict keys $groups]] {
        set es [dict get $groups $area]
        set newest [lindex $es 0 0]
        # The group with the newest entry is open.
        set open [expr {$area eq [lindex $entries 0 4] ? " open" : ""}]
        set titles {}
        foreach e [lrange $es 0 2] { lappend titles [title [lindex $e 3]] }
        set sum [oneLine [join $titles "; "] 140]
        set h "<details class=\"cl-group\"$open><summary><span class=\"cl-area\">[esc $area]</span> <span class=\"cl-count\">[llength $es]</span>"
        if {$newest ne ""} { append h " [timeTag $newest]" }
        append h " <span class=\"cl-sum\">[esc $sum]</span></summary>"
        append add \n [clHole $h] \n
        foreach e $es {
            # The time goes inside the list item, as a marker that the hook
            # html replaces in the text of the first line.
            set t [lindex $e 3]
            if {[lindex $e 0] ne ""} {
                set m [clHole "<time class=\"cl-entry-time\" datetime=\"[esc [lindex $e 0]]\">[esc [dict get $shows [lindex $e 0]]]</time>"]
                set m [string trim $m]
                set t [expr {[string match "- *" $t] ? "- $m [string range $t 2 end]" : "$m $t"}]
            }
            append add \n $t \n
        }
        append add \n [clHole "</details>"] \n
    }
    set head "## Unreleased\n"
    set i [string first $head $text]
    if {$i < 0} { error "CHANGELOG.md has no section \"## Unreleased\"" }
    set j [string first "\n## " $text [expr {$i + [string length $head]}]]
    set end [expr {$j < 0 ? [string length $text] : $j + 1}]
    set body [string trimright [string range $text [expr {$i + [string length $head]}] [expr {$end - 1}]] \n]
    set body "$body\n$add\n\n"
    return [string range $text 0 [expr {$i - 1}]]$head$body[string range $text $end end]
}

# Order of two entries by time, then number, then name.
proc z::newer {a b} {
    foreach i {0 1 2} {
        set x [lindex $a $i]
        set y [lindex $b $i]
        if {$x < $y} { return -1 }
        if {$x > $y} { return 1 }
    }
    return 0
}

# A hole for the groups of the unreleased entries: the marker paragraph.
proc z::clHole {html} {
    variable clHoles
    set n [llength $clHoles]
    lappend clHoles $html
    return "\nFMZCLH$n\n"
}

# The time ISO of a change as a time tag. The text comes from the third
# column of changes.tsv.
proc z::timeTag {iso} {
    variable shows
    return "<time datetime=\"[esc $iso]\">[esc [dict get $shows $iso]]</time>"
}

# The bold start of an entry, with no Markdown marks.
proc z::title {entry} {
    if {![regexp {\*\*(.+?)\*\*} $entry -> b]} { set b [lindex [split $entry \n] 0] }
    string trim [string map {` {}} $b] " .:-"
}

# TEXT cut near N characters at a space, with an ellipsis.
proc z::oneLine {text n} {
    if {[string length $text] <= $n} { return $text }
    set cut [string last " " $text [expr {$n - 2}]]
    if {$cut < $n / 2} { set cut [expr {$n - 2}] }
    return "[string trimright [string range $text 0 [expr {$cut - 1}]] " ;,.:"]\u2026"
}

# The area of an entry: a line with the comment area: NAME wins. Else the
# first widget or command in its bold start gives its area by the table
# below, then the keywords of the second table, then Core.
proc z::area {entry} {
    # A named area starts with a capital, and a name of compatibility is
    # Compatibility: "compatibility" and "Tk compatibility" made groups of
    # their own.
    if {[regexp -line {^<!--[ ]*area:[ ]*(.+?)[ ]*-->$} $entry -> a]} {
        if {[regexp -nocase {compatib} $a]} { return Compatibility }
        return [string toupper $a 0 0]
    }
    set b [title $entry]
    set map {
        Canvas {canvas draw photo image bitmap}
        Text {text}
        Themes {theme style}
        Web {webview wasm}
        Platforms {ios android mac win wayland x11}
        Widgets {entry listbox button label frame scale scrollbar spinbox menu menubutton
            checkbutton radiobutton toplevel panedwindow labelframe message badge toast
            notebook combobox treeview progressbar separator sizegrip}
    }
    set re {(?:ztk|ttk)::[A-Za-z_]+|\m[A-Za-z_]+\M}
    foreach w [regexp -all -inline $re $b] {
        regexp {::([A-Za-z_]+)} $w -> w
        foreach {area names} $map {
            if {[lsearch -exact $names [string tolower $w]] >= 0} {
                return [expr {$area eq "Canvas" ? "Canvas and drawing" : $area}]
            }
        }
        # A word of plain text is no name, only a ztk:: or ttk:: command or
        # a widget of the table: the loop goes on to the next word.
    }
    foreach {name pattern} {
        Docs {site|docs?|page|pages|reference}
        Compatibility {Tk suite|wish|compatib\w*}
        Themes {themes?|Ember|looks?}
        Web {wasm|web|browser}
        Platforms {Windows|macOS|Wayland|X11|Android|iOS}
        Bindings {Zig|Go|Rust|C API|bindings?|native API}
    } {
        if {[regexp -nocase "\\m(?:$pattern)\\M" $b]} { return $name }
    }
    return Core
}

# The releases of the changelog TEXT, newest first: a list of {VERSION
# DATE START END}, START and END the range of the section in TEXT.
proc z::releases {text} {
    set out {}
    set heads [regexp -all -indices -inline -line {^## (v[^ ]+)(?: \(([0-9-]+)\))?$} $text]
    set n [llength $heads]
    for {set i 0} {$i < $n} {incr i 3} {
        lassign [lindex $heads $i] s -
        set v [string range $text {*}[lindex $heads [expr {$i + 1}]]]
        set d [string range $text {*}[lindex $heads [expr {$i + 2}]]]
        set e [expr {$i + 3 < $n ? [lindex $heads [expr {$i + 3}] 0] - 1 : [string length $text] - 1}]
        lappend out [list $v $d $s $e]
    }
    return $out
}

# The page P of the changelog TEXT: the page changelog/ has the changes
# since the last release and the newest release; the page
# changelog/VERSION/ has the one release. Each page starts with the
# links to the other releases. Gives the Markdown, with the line FMZCLNAV
# where the links go, and the HTML of the links.
proc z::changelogPage {p text} {
    set rels [releases $text]
    set root [root $p]
    set here [expr {$p eq "changelog/" ? "" : [string trimright [string range $p 10 end] /]}]
    # The tabs: Latest, the 5 newest releases, the release of the page
    # when it is older, and All releases.
    set shown [lrange [lmap r $rels { lindex $r 0 }] 0 4]
    if {$here ni [list "" all] && $here ni $shown} { lappend shown $here }
    set tab {{href label on} {
        upvar root root
        return "<a href=\"$root$href\"[expr {$on ? " aria-current=\"page\"" : ""}]>[z::esc $label]</a>"
    }}
    set links [list [apply $tab changelog/ Latest [expr {$here eq ""}]]]
    foreach v $shown { lappend links [apply $tab changelog/$v/ [regsub {^v1\.0\.0-} $v {}] [expr {$v eq $here}]] }
    lappend links [apply $tab changelog/all/ "All releases" [expr {$here eq "all"}]]
    set nav "<nav class=\"cl-releases\" aria-label=\"Releases\">[join $links {}]</nav>"
    if {$here eq ""} {
        if {[string first "## Unreleased\n" $text] < 0} { error "CHANGELOG.md has no section \"## Unreleased\"" }
        set end [expr {[llength $rels] > 1 ? [lindex $rels 1 2] - 1 : [string length $text] - 1}]
        return [list "# Changelog\n\nFMZCLNAV\n\n[string trim [string range $text [string first "## Unreleased" $text] $end]]\n" $nav]
    }
    if {$here eq "all"} {
        # Each release with its date and the first line of its summary.
        set rows ""
        foreach r $rels {
            lassign $r v d s e
            set body [string trim [string range $text [string first \n $text $s] $e]]
            set first [lindex [split $body \n] 0]
            set sum [expr {[string match {-*} $first] || $first eq "" ? "" : $first}]
            if {[string length $sum] > 160} { set sum "[string range $sum 0 [string wordstart $sum 156]-1]…" }
            append rows "<li><a href=\"${root}changelog/$v/\">[esc $v]</a>[expr {$d ne "" ? " <span class=\"cl-date\">[esc $d]</span>" : ""}][expr {$sum ne "" ? "<p>[esc $sum]</p>" : ""}]</li>"
        }
        return [list "# All releases\n\nFMZCLNAV\n" "$nav<ul class=\"cl-all\">$rows</ul>"]
    }
    foreach r $rels {
        lassign $r v d s e
        if {$v ne $here} { continue }
        set body [string range $text [string first \n $text $s] $e]
        # The page has the release as its h1, so the areas (###) go up
        # one level, and no heading skips a level.
        set body [regsub -all -line {^#(#+) } $body {\1 }]
        set date [expr {$d ne "" ? "Released $d.\n\n" : ""}]
        return [list "# $v\n\nFMZCLNAV\n\n$date[string trim $body]\n" $nav]
    }
    error "CHANGELOG.md has no release $here"
}

proc z::source {page text} {
    variable pg
    set p [dict get $page page]
    set src [dict get $page src]
    dict set pg $p [dict create marks {} holes {} scripts {}]
    if {$src eq "CHANGELOG.md"} {
        # The links to the releases go in a hole: the Markdown escapes HTML.
        lassign [changelogPage $p [changelog $text]] text nav
        variable clHoles
        dict set pg $p holes [list $nav {*}$clHoles]
        set map [list FMZCLNAV FMZHOLE0]
        for {set i [expr {[llength $clHoles] - 1}]} {$i >= 0} {incr i -1} { lappend map FMZCLH$i FMZHOLE[expr {$i + 1}] }
        set text [string map $map $text]
    }
    set blocks [blocks $text]
    set edits {}
    set heading ""
    set count 0
    set n [llength $blocks]
    for {set i 0} {$i < $n} {incr i} {
        lassign [lindex $blocks $i] kind s e attrs btext
        if {$kind eq "heading"} {
            set heading [string trim $btext]
            if {$heading eq "Synopsis" && $i + 1 < $n} {
                lassign [lindex $blocks [expr {$i + 1}]] k2 s2 e2 a2
                if {$k2 eq "code" && [dict exists $a2 info] && [lindex [dict get $a2 info] 0] eq "tcl"} {
                    lappend edits [mark $p $text $s2 syn]
                }
            }
            continue
        }
        if {$kind eq "paragraph" && [skippedImage $src [string trim [string range $text $s [expr {$e - 1}]]]]} {
            lappend edits [list $s [expr {$e - 1}] ""]
            continue
        }
        if {$kind ne "html"} { continue }
        set c [string trim [string range $text $s [expr {$e - 1}]]]
        if {[string match <picture>* $c]} {
            lappend edits [list $s [expr {$e - 1}] [hole $p [picture $src $p $c]]]
            continue
        }
        if {![string match <!--* $c]} { continue }
        if {[regexp {^<!-- (live(?:; .*)?|showcase: \d+x\d+; narrow: \d+x\d+|widget: ([a-z0-9-]+);.*) -->$} $c -> m name]} {
            lassign [lindex $blocks [expr {$i + 1}]] k2 s2 e2 a2
            if {$k2 ne "code" || ![dict exists $a2 info] || [string trim [dict get $a2 info]] ne "tcl"} {
                error "a live marker is not just before a tcl block"
            }
            incr count
            set meta [dict create name $name id [expr {$name ne "" ? "live-$name" : "live-$count"}] alt "" \
                still [string match "*shot: update" $m] title "" window "" showcase {} resize "" shot 0]
            if {[regexp {; title: ([^;]+);} $m -> t]} { dict set meta title [string trim $t] }
            if {[regexp {(?:^|; )window: ([^;]+?)\s*(?:;|$)} $m -> t]} { dict set meta window $t }
            if {[string match "showcase: *" $m]} { dict set meta showcase [regexp -all -inline {\d+x\d+} $m] }
            if {[regexp {(?:^|; )resize: (\d+x\d+-\d+x\d+)\s*(?:;|$)} $m -> t]} { dict set meta resize $t }
            if {[dict get $meta title] eq ""} { dict set meta title [expr {$heading ne "" ? $heading : $name}] }
            lappend edits [list $s [expr {$s2 - 1}] ""]
            if {$name ne ""} {
                # An image paragraph of the same shot just before the
                # marker goes into the figure.
                if {$i > 0} {
                    lassign [lindex $blocks [expr {$i - 1}]] k0 s0 e0
                    set ptext [string trim [string range $text $s0 [expr {$e0 - 1}]]]
                    if {$k0 eq "paragraph" && [regexp "^!\\\[(\[^\\\]]*)\\\]\\((\[^)\\s]*widget-$name-light\\.png)\\)\$" $ptext -> alt]} {
                        dict set meta alt $alt
                        lappend edits [list $s0 [expr {$e0 - 1}] ""]
                    }
                }
                dict set meta shot [expr {[shotFile widget-$name-light.png] ne ""}]
            }
            lappend edits [mark $p $text $s2 [list live $meta]]
            continue
        }
        if {[regexp {^<!-- figure: ([a-z0-9-]+) \| (.+?) \| (.+) -->$} $c -> name alt caption]} {
            # A row: the figure lines of one paragraph, with no blank line
            # between them.
            set figs [list [figure $p $name $alt $caption]]
            set end $e
            while {$i + 1 < $n} {
                lassign [lindex $blocks [expr {$i + 1}]] k2 s2 e2
                set c2 [string trim [string range $text $s2 [expr {$e2 - 1}]]]
                if {$k2 ne "html" || [string trim [string range $text $end [expr {$s2 - 1}]] " "] ne "\n"
                    || ![regexp {^<!-- figure: ([a-z0-9-]+) \| (.+?) \| (.+) -->$} $c2 -> name alt caption]} { break }
                lappend figs [figure $p $name $alt $caption]
                set end $e2
                incr i
            }
            set h [expr {[llength $figs] > 1 ? "<div class=\"pfig-row\">[join $figs ""]</div>\n" : [lindex $figs 0]}]
            lappend edits [list $s [expr {$end - 1}] [hole $p $h]]
            continue
        }
        switch -regexp -matchvar m -- $c {
            {^<!-- replay: ([a-z0-9-]+) -->$} { set h [replay $p [lindex $m 1]] }
            {^<!-- toy-picker -->$} { set h [toyPicker $p] }
            {^<!-- toy-card: ([a-z]+) -->$} { set h [toyCard $p [lindex $m 1]] }
            {^<!-- toy-play: ([a-z]+) -->$} { set h [toyPlay $p [lindex $m 1]] }
            {^<!-- stage: (toy-[a-z0-9-]+) -->$} { set h [stage $p [lindex $m 1]] }
            {^<!-- widget-grid -->$} { set h [grid $p] }
            {^<!-- tabs -->$} { set h "\x01tabs\x01" }
            {^<!-- tab: (.+?) -->$} { set h "\x01tab\x01[lindex $m 1]\x01" }
            {^<!-- end tabs -->$} { set h "\x01endtabs\x01" }
            {^<!-- more: (.+?) -->$} { set h "<details class=\"more\"><summary>[lindex $m 1]</summary>" }
            {^<!-- sheet: ([a-z]+) -->$} { set h [contactSheet $p [lindex $m 1] $text] }
            {^<!-- app: ([a-z]+); size: (\d+)x(\d+) -->$} { set h [appFigure $p {*}[lrange $m 1 3]] }
            {^<!-- mascot -->$} { set h [mascotCards $p] }
            {^<!-- end more -->$} { set h "</details>" }
            default { set h "" }
        }
        lappend edits [list $s [expr {$e - 1}] [expr {$h eq "" ? "" : [hole $p $h]}]]
    }
    # The marks go into the info string: an edit that inserts " fm:N" at
    # the end of the first line of the block.
    foreach ed [lsort -integer -decreasing -index 0 $edits] {
        lassign $ed s e new
        set text "[string range $text 0 [expr {$s - 1}]]$new[string range $text [expr {$e + 1}] end]"
    }
    return $text
}

# An edit that marks the code block at START with KIND: " fm:N" at the
# end of its first line.
proc z::mark {p text start kind} {
    variable pg
    set marks [dict get $pg $p marks]
    lappend marks $kind
    dict set pg $p marks $marks
    set nl [string first \n $text $start]
    return [list $nl [expr {$nl - 1}] " fm:[expr {[llength $marks] - 1}]"]
}

# The first picture of the README: a light and a dark file, as GitHub
# shows them.
proc z::picture {src p c} {
    if {![regexp {<source media="\(prefers-color-scheme: dark\)" srcset="([^"]+)">} $c -> dark]
        || ![regexp {<img src="([^"]+)" width="(\d+)" alt="([^"]+)">} $c -> light width alt]} {
        error "a <picture> needs a dark <source> and an <img> with src, width, and alt"
    }
    return "<p class=\"hero-pic\"><picture><source media=\"(prefers-color-scheme: dark)\" srcset=\"[image $src $p $dark]\"><img src=\"[image $src $p $light]\" width=\"$width\" alt=\"$alt\"></picture></p>"
}

# The path of the picture FILE of assets/shots/: a stored picture of
# docs/site/shots/, or a picture that the build makes in
# zig-out/fm/shots/ (tools/site-prepare.tcl). Empty when neither has it.
proc z::shotFile {file} {
    foreach dir {docs/site/shots zig-out/fm/shots} {
        if {[isfile $dir/$file]} { return $dir/$file }
    }
    return ""
}

# The grid of the contact sheet NAME (`<!-- sheet: NAME -->`,
# build-docs.py sheet_fill): a row of cells for each group of
# zig-out/fm/sheets.txt (tools/sheets.tcl), each cell a picture in
# the light and the dark scheme with its names and its note. The notes of
# the `<!-- same: A B: TEXT -->` lines of TEXT follow the grid.
# tools/site-prepare.tcl of ztk checks the cells with the same pixels.
proc z::contactSheet {p name text} {
    variable sizes
    set root [root $p]assets/sheets/
    set groups {}
    foreach line [split [string trim [fm::read zig-out/fm/sheets.txt]] \n] {
        lassign [split $line \t] sheet cell group note labels
        if {$sheet ne $name} { continue }
        dict lappend groups $group [list $cell $note [lmap x [split $labels |] { if {$x eq ""} continue; set x }]]
    }
    if {![dict size $groups]} { error "$p: no sheet $name in tools/sheets.tcl" }
    set rows ""
    dict for {group cells} $groups {
        set out ""
        foreach c $cells {
            lassign $c cell note names
            lassign [dict get $sizes zig-out/fm/sheets/$name/$cell-light.png] w h
            set file $root$name/$cell
            set css [expr {$name eq "cursors" ? " style=\"cursor: [esc [string range $note 4 end]]\"" : ""}]
            set labels [join [lmap n $names { string cat "<code>[esc $n]</code>" }] ""]
            if {$labels eq ""} { set labels "<code>(CSS only)</code>" }
            set small [expr {$note ne "" ? "<small>[esc $note]</small>" : ""}]
            set alt [expr {[llength $names] ? [join $names " "] : $note}]
            append out "<span class=\"ref-look-cell sheet-cell\"$css><picture><source srcset=\"[esc $file]-dark.png\" media=\"(prefers-color-scheme: dark)\"><img src=\"[esc $file]-light.png\" width=\"[expr {$w / 2}]\" height=\"[expr {$h / 2}]\" loading=\"lazy\" alt=\"[esc $alt]\"></picture>$labels$small</span>"
        }
        append rows "<div class=\"ref-look-row\">$out</div>"
    }
    set notes ""
    foreach {- a b t} [regexp -all -inline -line {^<!-- same: ([a-z0-9_-]+) ([a-z0-9_-]+): (.+?) -->$} $text] {
        append notes "<li>[inline $t]</li>"
    }
    return "<figure class=\"ref-look sheet\">$rows</figure>[expr {$notes ne "" ? "<ul class=\"sheet-notes\">$notes</ul>" : ""}]\n"
}

# Each {{why.NAME}} of a page as its value, and each why:NAME.png
# picture as the picture of assets/why/ with its size (build-docs.py
# why_fill). The values and the pictures come from
# zig-out/fm/why.tsv and zig-out/fm/why/ (tools/site-prepare.tcl of ztk).
proc z::why {p body} {
    variable sizes
    variable whyValues
    if {[string first "\{\{why." $body] < 0 && [string first {"why:} $body] < 0} { return $body }
    if {![info exists whyValues]} {
        set whyValues {}
        foreach line [split [fm::read zig-out/fm/why.tsv] \n] {
            if {[regexp {^([a-z_]+)\t(.*)$} $line -> name v]} {
                dict set whyValues $name [string map {\\n \n \\t \t \\\\ \\} $v]
            }
        }
    }
    set out ""
    set pos 0
    foreach {m n} [regexp -all -inline -indices {\{\{why\.([a-z_]+)\}\}} $body] {
        set name [string range $body {*}$n]
        if {![dict exists $whyValues $name]} { error "$p: no value why.$name from docs/why/measure.tcl" }
        append out [string range $body $pos [expr {[lindex $m 0] - 1}]] [esc [dict get $whyValues $name]]
        set pos [expr {[lindex $m 1] + 1}]
    }
    set body $out[string range $body $pos end]
    set root [root $p]assets/why/
    set out ""
    set pos 0
    foreach {m n} [regexp -all -inline -indices {<img src="why:([a-z0-9-]+\.png)" } $body] {
        set name [string range $body {*}$n]
        if {![dict exists $sizes zig-out/fm/why/$name]} { error "$p: no picture $name from docs/why/measure.tcl" }
        lassign [dict get $sizes zig-out/fm/why/$name] w h
        append out [string range $body $pos [expr {[lindex $m 0] - 1}]] "<img src=\"[esc $root$name]\" width=\"[expr {$w / 2}]\" height=\"[expr {$h / 2}]\" "
        set pos [expr {[lindex $m 1] + 1}]
    }
    return $out[string range $body $pos end]
}

# 1 when the paragraph C of SRC is only an image of docs/site/shots/ that
# tools/pictures.py skipped (zig-out/fm/shots/skipped.txt): the program
# that made the pictures has no command that the picture needs, as the
# release before a new command. The page then shows no image.
proc z::skippedImage {src c} {
    if {![regexp {^!\[[^\]]*\]\(([^)\s]+)\)$} $c -> href]} { return 0 }
    set target [resolve $src $href]
    set file [regsub {^.*/} $target ""]
    if {![string match docs/site/shots/* $target] || [shotFile $file] ne ""} { return 0 }
    if {![isfile zig-out/fm/shots/skipped.txt]} { return 0 }
    expr {$file in [split [fm::read zig-out/fm/shots/skipped.txt] \n]}
}

# The URL of a picture of docs/site/shots/ from the page P of SRC, or of
# a picture that the build makes, by its URL on the site.
proc z::image {src p href} {
    # A picture that the build makes has the URL of the site in the
    # README (GitHub shows it from there): the same file of assets/shots/.
    if {[regexp {^https://beetlebug\.org/ztk/assets/shots/([^/]+)$} $href -> file]} {
        if {[shotFile $file] eq ""} { error "the image is not a picture of the build: $href" }
        return [root $p]assets/shots/$file
    }
    set target [resolve $src $href]
    if {![string match docs/site/shots/* $target] || [shotFile [regsub {^.*/} $target ""]] eq ""} {
        error "the image is not a file in docs/site/shots: $href"
    }
    return [root $p]assets/[string range $target 10 end]
}

# A picture of a platform page in the light and the dark scheme, or an
# empty string when docs/site/shots has no file of NAME.
proc z::figure {p name alt caption} {
    variable sizes
    set root [root $p]assets/shots/
    set light ""
    foreach f [list $name-light.png $name.png] {
        if {[expr {[shotFile $f] ne ""}]} { set light $f; break }
    }
    if {$light eq ""} { return "" }
    lassign [dict get $sizes [shotFile $light]] w h
    set w [expr {$w / 2}]
    set h [expr {$h / 2}]
    set source ""
    if {[expr {[shotFile $name-dark.png] ne ""}]} {
        set source "<source srcset=\"$root$name-dark.png\" media=\"(prefers-color-scheme: dark)\">"
    }
    set tall [expr {$h > $w ? " tall" : ""}]
    return "<figure class=\"pfig$tall\"><picture>$source<img src=\"$root$light\" width=\"$w\" height=\"$h\" alt=\"[esc $alt]\" loading=\"lazy\"></picture><figcaption>[inline $caption]</figcaption></figure>\n"
}

proc z::toy {p name} {
    variable toys
    foreach g $toys { if {[dict get $g name] eq "toy-$name"} { return $g } }
    error "$p: no game docs/toys/$name.tcl"
}

proc z::script {p name} {
    variable pg
    dict set pg $p scripts $name 1
}

# The Toys page: a button for each game, one frame, the code of each
# game in a hidden pre (assets/toys.js), and the notes of each game.
proc z::toyPicker {p} {
    variable toys
    variable pageOf
    set root [root $p]
    set buttons ""
    set pres ""
    set notes ""
    foreach g $toys {
        set n [dict get $g name]
        set t [dict get $g title]
        append buttons "<button type=\"button\" data-game=\"$n\" aria-pressed=\"false\"><img src=\"${root}assets/shots/widget-$n-dark.png\" width=\"160\" height=\"90\" alt=\"\"><span>[esc $t]</span></button>"
        append pres "<pre hidden class=\"toy-game\" data-name=\"$n\" data-slug=\"[slug $t]\" data-title=\"[esc $t]\" data-shot=\"${root}assets/shots/widget-$n\">[esc [dict get $g code]]</pre>"
        set other [dict get $pageOf [dict get $g page]]
        set design [dict get $pageOf [dict get $g design]]
        set hidden [expr {$g eq [lindex $toys 0] ? "" : " hidden"}]
        append notes "<div class=\"toy-note\" data-for=\"$n\"$hidden><p><b>[esc $t]</b>. [esc [dict get $g pitch]]</p><p class=\"muted\">The widget: <a href=\"[rel $p $other]\"><code>[esc [dict get $g widget]]</code></a>. <a href=\"[rel $p $design]\">Learn how [esc $t] works</a>.</p></div>"
    }
    set first [lindex $toys 0]
    set n [dict get $first name]
    set meta [dict create name $n id live-toys alt "The title screen of [dict get $first title]" still 1 \
        shot [expr {[shotFile widget-$n-light.png] ne ""}]]
    return "<div class=\"toy-picker\"><div class=\"toy-pick\" role=\"group\" aria-label=\"Pick a game\">$buttons</div>[live $p $meta [dict get $first code]]$notes$pres</div>\n"
}

# A card of a widget page: the shot, the name, and a link to the game on
# the Toys page.
proc z::toyCard {p name} {
    variable pageOf
    set g [toy $p $name]
    set root [root $p]
    set n [dict get $g name]
    set t [esc [dict get $g title]]
    return "<a class=\"toy-card\" href=\"[rel $p [dict get $pageOf docs/toys.md]]?game=[slug [dict get $g title]]\"><picture><source srcset=\"${root}assets/shots/widget-$n-dark.png\" media=\"(prefers-color-scheme: dark)\"><img src=\"${root}assets/shots/widget-$n-light.png\" width=\"240\" height=\"135\" alt=\"\" loading=\"lazy\"></picture><span class=\"tc-text\"><span class=\"tc-kicker\">A game on this widget</span><b>$t</b><span>[esc [dict get $g pitch]]</span><span class=\"tc-go\">Play $t &#8594;</span></span></a>\n"
}

# One game in its frame, to play on the page of its tutorial.
proc z::toyPlay {p name} {
    set g [toy $p $name]
    set n [dict get $g name]
    set meta [dict create name $n id live-$n alt "The title screen of [dict get $g title]" still 1 \
        shot [expr {[shotFile widget-$n-light.png] ne ""}]]
    return [live $p $meta [dict get $g code]]
}

# A replay (docs/site/replays/NAME.json, assets/replay.js) and the live
# snippet that it drives.
proc z::replay {p name} {
    set rec [json docs/site/replays/$name.json]
    set first [firstScript $rec]
    set root [root $p]
    return "<div class=\"replay\" data-src=\"${root}assets/replays/$name.json\"><h2 class=\"rp-title\">[esc [dict get $rec title]]</h2></div>[live $p [dict create name "" id live-replay-$name] $first]<script type=\"module\" src=\"${root}assets/replay.js\"></script>\n"
}

proc z::firstScript {rec} {
    foreach s [dict get $rec steps] { if {[dict exists $s script]} { return [dict get $s script] } }
    return ""
}

# A build replay of a toy on a stage of fixed size (assets/stage.js).
proc z::stage {p name} {
    set rec [json docs/site/replays/$name.json]
    set root [root $p]
    set fig [live $p [dict create name $name id live-stage-$name] [firstScript $rec]]
    return "<section class=\"stage\" data-src=\"${root}assets/replays/$name.json\" tabindex=\"0\" aria-label=\"[esc [dict get $rec title]]. Left and Right step, Space plays.\"><div class=\"st-bar\"><button type=\"button\" class=\"st-prev\" aria-label=\"Previous step\">&#9664;</button><button type=\"button\" class=\"st-play\">Play</button><button type=\"button\" class=\"st-next\" aria-label=\"Next step\">&#9654;</button><input type=\"range\" class=\"st-range\" min=\"0\" max=\"0\" value=\"0\" aria-label=\"Step\"><span class=\"st-label\" aria-live=\"polite\"></span></div><ol class=\"st-steps\" aria-label=\"The prompts and the answers\"></ol><div class=\"st-code\" aria-label=\"The code of the step\"><pre><code></code></pre></div><div class=\"st-view\">$fig<div class=\"st-mark\" aria-hidden=\"true\"><span></span></div></div></section><script type=\"module\" src=\"${root}assets/stage.js\"></script><script type=\"module\" src=\"${root}assets/showcase.js\"></script>\n"
}

# The widget snippets of the widget pages for the overview grid: name,
# title, kind, page, and anchor, in the order of the pages.
proc z::widgetList {} {
    variable widgets
    variable pageOf
    if {[llength $widgets]} { return $widgets }
    dict for {src page} $pageOf {
        if {![string match docs/widgets/* $src] || [string match *README.md $src]} { continue }
        set text [fm::read $src]
        set heading ""
        set blocks [blocks $text]
        set n [llength $blocks]
        for {set i 0} {$i < $n} {incr i} {
            lassign [lindex $blocks $i] kind s e attrs btext
            # The text of the heading from the source, with each code span
            # kept as plain text: the parsed text drops the code spans, so a
            # heading such as `ztk::terminal` gave a card with no name.
            if {$kind eq "heading"} {
                regsub {^#+\s*} [string trim [string range $text $s [expr {$e - 1}]]] {} heading
                set heading [string map [list "`" ""] $heading]
                continue
            }
            if {$kind ne "html"} { continue }
            set c [string trim [string range $text $s [expr {$e - 1}]]]
            if {![regexp {^<!-- widget: ([a-z0-9-]+);(.*) -->$} $c -> name m]} { continue }
            if {[string match toy-* $name] || ![expr {[shotFile widget-$name-light.png] ne ""}]} { continue }
            set title [expr {[regexp {(?:^|;)\s*title: ([^;]+);} $m -> t] ? [string trim $t] : $heading}]
            lassign [lindex $blocks [expr {$i + 1}]] k2 s2 e2
            set words {}
            foreach line [split [codetext $text $s2 $e2] \n] {
                if {[string trim $line] eq "" || [string match #* $line]} { continue }
                set w [lindex [regexp -inline {\S+} $line] 0]
                if {$w ni {set proc bind after foreach wm}} { lappend words $w }
            }
            set kind Tk
            # A ztk widget: a ztk:: command other than ztk::style, which
            # only styles a Tk or a ttk widget.
            set own [lsearch -all -inline -not -exact $words ztk::style]
            if {[llength [lsearch -all -inline -glob $own ztk::*]]} {
                set kind ztk
            } elseif {[llength $words] && [string match ttk::* [lindex $words 0]]} {
                set kind ttk
            }
            lappend widgets [list $name $title $kind $page live-$name]
        }
    }
    return $widgets
}

# The overview grid: one card for each widget snippet.
proc z::grid {p} {
    set root [root $p]
    set cards ""
    foreach w [widgetList] {
        lassign $w name title kind other anchor
        append cards "<a class=\"wcard\" href=\"[rel $p $other]#$anchor\"><picture><source srcset=\"${root}assets/shots/widget-$name-dark.png\" media=\"(prefers-color-scheme: dark)\"><img src=\"${root}assets/shots/widget-$name-light.png\" width=\"360\" height=\"240\" alt=\"\" loading=\"lazy\"></picture><span class=\"wname\">[esc $title]</span><span class=\"wkind\">$kind</span></a>"
    }
    return "<div class=\"wgrid\">$cards</div>\n"
}

# ---- live examples

# The text of the title bar of an example window: the `wm title` of the
# code, or else the first fallback that is not empty.
proc z::wtitle {code args} {
    if {[regexp -line {^wm title \. (?:"([^"$\[\\]*)"|\{([^\}]*)\}|([^\s"\{$\[\\]+))\s*$} $code -> a b c]} {
        foreach g [list $a $b $c] { if {$g ne ""} { return $g } }
        return ""
    }
    foreach f $args { if {$f ne ""} { return $f } }
    return ztk
}

proc z::titlebar {title} {
    return "<div class=\"ld-wbar\"><span class=\"ld-wtitle\">[esc $title]</span><span class=\"ld-wctl\" aria-hidden=\"true\"><i class=\"min\"></i><i class=\"max\"></i><i class=\"close\"></i></span></div>"
}

# The bar of a live example, above its window (ztk#1856): one row of a
# fixed height, in the order Live, the view (Narrow, Wide, Reset), the
# look (the renderer and the theme), the tools (X-ray, Inspect, Console),
# the language of the example (live.js adds it on a widget page), and
# Copy link as an icon. live.js moves the controls that do not fit into
# the menu More at the end, from the right. The frame time is under the
# window (.ld-hud of live.js).
proc z::demobar {resize} {
    set b [list apply {{act text title {extra ""}} {
        return "<button type=\"button\" data-act=\"$act\" title=\"[z::esc $title]\"$extra>$text</button>"
    }}]
    set out {<span class="ld-tag">Live</span>}
    if {$resize ne ""} {
        lassign [split $resize -] lo hi
        append out [{*}$b narrow Narrow "Make the window [lindex [split $lo x] 0] pixels wide"]
        append out [{*}$b wide Wide "Make the window [lindex [split $hi x] 0] pixels wide"]
    }
    append out [{*}$b reset Reset "Put back the code of the page"]
    append out {<select data-act="renderer" title="The renderer of the window" aria-label="Renderer"><option value="auto">Auto</option><option value="webgpu">WebGPU</option><option value="webgl2">WebGL 2</option><option value="cpu">CPU</option></select>}
    append out {<select data-act="theme" title="The theme of the window" aria-label="Theme"><option value="ember">Ember</option><option value="modern">Modern</option><option value="classic">Classic Tk</option><option value="pixel">Pixel</option><option value="mono">Mono</option><option value="phosphor">Phosphor</option><option value="blueprint">Blueprint</option><option value="deck">Deck</option></select>}
    append out [{*}$b xray X-ray "Show the box of each widget and the cells of each grid" { aria-pressed="false"}]
    append out [{*}$b inspect Inspect "Point at a widget to see its options; click it to edit them" { aria-pressed="false"}]
    append out [{*}$b console Console "Type Tcl commands, such as ztk::debug explain, into the running window" { aria-pressed="false"}]
    append out [{*}$b share {<svg viewBox="0 0 16 16" width="16" height="16" aria-hidden="true"><path d="M6.5 9.5l3-3M7 4.5l1.3-1.3a2.5 2.5 0 013.5 3.5L10.5 8M9 11.5l-1.3 1.3a2.5 2.5 0 01-3.5-3.5L5.5 8" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/></svg>} "Copy a link to this code in the playground" { class="ld-icon" aria-label="Copy link"}]
    return "<figcaption class=\"ld-bar\">$out</figcaption>"
}

# The HTML of a live snippet (build-docs.py live_figure). P is the page,
# or "" for the landing page.
proc z::live {p meta code} {
    foreach k {name id alt still title window showcase resize shot} d {"" "" "" 0 "" "" {} "" 0} {
        if {![dict exists $meta $k]} { dict set meta $k $d }
    }
    if {$p ne "\x00"} { script $p live }
    set root [root $p]
    set name [dict get $meta name]
    if {[dict get $meta shot]} {
        set alt [esc [expr {[dict get $meta alt] ne "" ? [dict get $meta alt] : "The widget $name"}]]
        set pic "<picture><source srcset=\"${root}assets/shots/widget-$name-dark.png\" media=\"(prefers-color-scheme: dark)\"><img src=\"${root}assets/shots/widget-$name-light.png\" width=\"360\" height=\"240\" alt=\"$alt\" loading=\"lazy\"></picture>"
    } else {
        set pic {<span class="ld-empty">The live window shows here.</span>}
    }
    set data [expr {$name ne "" ? " data-name=\"[esc $name]\"" : ""}]
    if {[dict get $meta still] && [dict get $meta shot]} { append data { data-still="1"} }
    set codeHtml "<div class=\"ld-code\"><pre><code class=\"language-tcl\">[esc $code]</code></pre></div>"
    set lines [regexp -all \n $code]
    if {[llength [dict get $meta showcase]]} {
        script $p showcase
        lassign [lmap x [dict get $meta showcase] { split $x x }] wh nwh
        lassign $wh w h
        lassign $nwh nw nh
        return "<figure class=\"showcase\" data-size=\"${w}x$h\" data-narrow=\"${nw}x$nh\" style=\"--ar: $w / $h; --nar: $nw / $nh\"><div class=\"sc-stage\"><p class=\"sc-poster\">The piece starts when it comes into view. It needs JavaScript and WebAssembly.</p></div><details class=\"sc-code\"><summary>The code: $lines lines of Tcl</summary>$codeHtml</details></figure>\n"
    }
    if {[string match toy-* $name]} {
        script $p toys
        set pic [string map {{width="360" height="240"} {width="480" height="270"}} $pic]
        return "<figure class=\"live-demo toy\" id=\"[dict get $meta id]\"$data data-size=\"480x270\"><div class=\"ld-view\"><div class=\"ld-frame\">$pic</div></div><details class=\"ld-more\"><summary>The code: $lines lines of Tcl</summary>$codeHtml<div class=\"ld-bar\"><span class=\"ld-tag\">Live</span></div></details><div class=\"ld-err\" role=\"status\" hidden></div></figure>\n"
    }
    set title [wtitle $code [dict get $meta window] [dict get $meta title] $name]
    set cls live-demo
    if {[dict get $meta resize] ne ""} {
        append data " data-resize=\"[dict get $meta resize]\""
        append cls " resizable"
    }
    set codeHtml [nativeTabs [dict get $meta id] $name $codeHtml]
    return "<figure class=\"$cls\" id=\"[dict get $meta id]\"$data>[demobar [dict get $meta resize]]$codeHtml<div class=\"ld-view\"><div class=\"ld-win\">[titlebar $title]<div class=\"ld-frame\">$pic</div></div></div><div class=\"ld-err\" role=\"status\" hidden></div></figure>\n"
}

# The example NAME in the native API: the programs of examples/widgets/
# in C, Zig, Go, and Rust (tools/widget-langs.tcl builds and checks
# them). With one or more of them, the code of the figure is a tab group:
# the tab Tcl has CODEHTML, the editor of the live window, and each other
# tab has the program of its language. docs/site/tabs.js opens the tab of
# the language menu of the page. The leading comment lines of a program
# (its license line) do not show.
proc z::nativeTabs {id name codeHtml} {
    if {$name eq ""} { return $codeHtml }
    set tabs {}
    foreach {label lang file} [list C c examples/widgets/c/$name.c Zig zig examples/widgets/zig/$name.zig \
            Go go examples/widgets/go/$name/main.go Rust rust examples/widgets/rust/src/bin/$name.rs] {
        if {![isfile $file]} { continue }
        set lines [split [string trimright [fm::read $file] \n] \n]
        while {[llength $lines] && [regexp {^(//.*|\s*)$} [lindex $lines 0]]} { set lines [lrange $lines 1 end] }
        lappend tabs $label "<p class=\"ld-runs\">The window runs the Tcl version.</p><pre><code class=\"language-$lang\">[esc [join $lines \n]]</code></pre>"
    }
    if {![llength $tabs]} { return $codeHtml }
    set g "<div class=\"ld-src\"><div class=\"tabs ld-langs\">"
    set k 0
    foreach {label html} [list Tcl $codeHtml {*}$tabs] {
        set key $id-lang$k
        set cls [expr {$k == 0 ? "tab" : "tab ld-native"}]
        append g "<input type=\"radio\" name=\"$id-lang\" id=\"$key\" data-tab=\"$label\"[expr {$k == 0 ? " checked" : ""}]><label for=\"$key\">$label</label><div class=\"$cls\">$html</div>"
        incr k
    }
    return "$g</div></div>"
}

# ---- fence

proc z::fence {page info text} {
    variable pg
    set p [dict get $page page]
    set lang [lindex $info 0]
    set k ""
    foreach w $info { if {[regexp {^fm:(\d+)$} $w -> k]} break }
    if {$k eq ""} {
        if {$lang eq "console"} { return [console $text] }
        return ""
    }
    set kind [lindex [dict get $pg $p marks] $k]
    switch -- [lindex $kind 0] {
        syn { return "<pre class=\"ref-syn\"><code>[synopsis [string trimright $text \n]]</code></pre>\n" }
        live { return [live $p [lindex $kind 1] $text] }
    }
    return ""
}

# A session of the shell: a line that starts with "$ " is a command, and
# the other lines are its output.
proc z::console {text} {
    set lines {}
    foreach line [split [string trimright $text \n] \n] {
        if {[string match {$ *} $line]} {
            lappend lines "<span class=\"ref-p\">\$ </span>[esc [string range $line 2 end]]"
        } else {
            lappend lines [esc $line]
        }
    }
    return "<pre class=\"ref-ex session\"><code>[join $lines \n]</code></pre>\n"
}

# ---- languages

# The language switch of a page of the reference of a widget: the
# synopsis and the table of options, in Tcl, C, Zig, Go, and Rust. The
# names come from bindings/langs.json (tools/api-gen/langs.zig, `zig build
# bindings`). Each switch is a tab group, so docs/site/tabs.js keeps the
# language of the reader from group to group and from page to page. A page
# of a command with no form in the Zig API stays as it is. The pages of
# the reference come from the hook pages, so z::pages calls this.
proc z::langs {p body} {
    variable langWidgets
    if {![info exists langWidgets]} {
        set langWidgets {}
        foreach w [dict get [ztcl::json parse [fm::read bindings/langs.json]] widgets] {
            dict set langWidgets [dict get $w command] $w
        }
    }
    if {[regexp {^reference/([^/]+)/([^/]+)/$} $p -> slug sub]} { return [langSub $p $slug $sub $body] }
    # A page of a command of the ztk module, such as commands/terminal/ or
    # commands/win/jumplist/.
    if {[regexp {^commands/([a-z_]+(?:/[a-z_]+)?)/$} $p -> n]} {
        set cmd ztk::[string map {/ ::} $n]
        set slug ztk-[string map {/ -} $n]
        # The title of the page names the command, such as `flex`.
        if {![catch {fm::read docs/commands/$n.md} md]} { regexp {^# `([^`]+)`} $md -> cmd }
    } elseif {[regexp {^reference/([^/]+)/$} $p -> slug]} {
        set cmd [string map {ttk- ttk:: ztk- ztk::} $slug]
    } else { return $body }
    if {![dict exists $langWidgets $cmd]} { return [langCmd $p $slug $cmd $body] }
    set w [dict get $langWidgets $cmd]
    set m [langSynAt $body]
    if {[llength $m]} {
        set syn [string range $body {*}$m]
        set body [string replace $body {*}$m [langTabs syn$slug [list Tcl $syn \
            C [langPre c [langCall c $w]] Zig [langPre zig [langCall zig $w]] \
            Go [langPre go [langCall go $w]] Rust [langPre rust [langCall rust $w]]]]]
    }
    if {[regexp -indices {<table class="ref-opts">.*?</table>} $body m]} {
        set tcl [string range $body {*}$m]
        set tabs [list Tcl $tcl]
        foreach {name i type} {C 1 4 Zig 1 3 Go 2 5 Rust 1 6} {
            set rows ""
            foreach o [dict get $w options] {
                set opt [lindex $o 0]
                set href [expr {[string match -* $opt] ? "#$opt" : "../[string map {:: -} $opt]/"}]
                append rows "<tr><td><code>[esc [lindex $o $i]]</code></td><td><code>[esc [lindex $o $type]]</code></td><td><a href=\"$href\"><code>[esc $opt]</code></a></td></tr>"
            }
            set opts [dict get $w [expr {$name eq "Zig" ? "type" : "[string tolower $name]_options"}]]
            if {$name eq "Zig"} { set opts "ztk.$opts.Options" }
            lappend tabs $name "<p class=\"ref-p\">The fields of <code>[esc $opts]</code>. A field that is not set keeps the value of the widget.</p><table class=\"ref-opts ref-lang\"><thead><tr><th>Field</th><th>Type</th><th>Tcl option</th></tr></thead><tbody>$rows</tbody></table>"
        }
        set body [string replace $body {*}$m [langTabs opt$slug $tabs]]
    }
    set body [langOptExamples $slug $w $body]
    set body [langOptBlocks $slug $w $body]
    return [langScript $p $body]
}

# The examples of the options of a widget page of the reference in each
# language of the native API (Q366). An example in the form
#
#     % W .p -opt VALUE ...      (the create, with options)
#     > .p configure -opt VALUE  (a change, any count)
#     > .p cget -opt             (a read)
#     RESULT
#
# gets a tab for C, Zig, Go, and Rust, with the fields, the types, and the
# getters of bindings/langs.json. An example of another form, or with an
# option that is no field of the native API, gets a tab with a note: the
# switch of the language never shows Tcl in the place of another
# language with no word about it.
proc z::langOptExamples {slug w body} {
    variable paneLang
    set opts [dict create]
    foreach o [dict get $w options] { dict set opts [lindex $o 0] $o }
    set out ""
    set at 0
    set k 0
    foreach {all err code} [regexp -all -inline -indices {<pre class="ref-ex( ref-ex-err)??"><code>(.*?)</code></pre>} $body] {
        set html [string range $body {*}$all]
        set text [unesc [regsub -all {<[^>]+>} [string range $body {*}$code] ""]]
        set isErr [expr {[lindex $err 0] >= 0 && [lindex $err 1] >= [lindex $err 0]}]
        set tabs [list Tcl $html]
        # The reference of ztcl puts the examples of a section in one
        # block, with a blank line between two examples: each one gets its
        # own form. An example with a line -errorcode is an error.
        set parts [split [regsub -all {\n\s*\n} [string trim $text] \x00] \x00]
        foreach lang {C Zig Go Rust} {
            set one ""
            foreach part $parts {
                set err [expr {$isErr || [regexp -line {^-errorcode } $part]}]
                append one [langOptOne [string tolower $lang] $w $opts $part $err]
            }
            lappend tabs $lang $one
            # The first example of the page in each language, for the pane
            # of the search panel (z::paneLangFile).
            if {$k == 0} { dict set paneLang $slug $lang $one }
        }
        append out [string range $body $at [expr {[lindex $all 0] - 1}]] [langTabs optex$slug$k $tabs]
        set at [expr {[lindex $all 1] + 1}]
        incr k
    }
    append out [string range $body $at end]
    return $out
}

# The block "Set and get" of each option of a widget page of the
# reference (ztk#1868): a tab group of Tcl, C, Zig, Go, and Rust, each
# with the option at create, a change after the create, and a read with
# its value in a comment. The value is the first value of the option in
# the examples of its section (an example of an error does not count),
# else in its pictures, else ztk::langopt::default of its type. An option
# that the binding can not set or read gets a line that says so, and a
# row in the gaps of z::langGaps.
proc z::langOptBlocks {slug w body} {
    variable langGaps
    variable paneOpts
    set opts [dict create]
    foreach o [dict get $w options] { dict set opts [lindex $o 0] $o }
    set heads [regexp -all -inline -indices {<h3 id="(-[^"]+)">} $body]
    set out ""
    set at 0
    set k 0
    foreach {m id} $heads {
        incr k
        set o [unesc [string range $body {*}$id]]
        if {![dict exists $opts $o]} { continue }
        # The end of the section: the next heading of level 2 or 3.
        set from [expr {[lindex $m 1] + 1}]
        if {![regexp -indices -start $from {<h[23][ >]} $body e]} { set e [list [string length $body]] }
        set end [lindex $e 0]
        set sec [string range $body $from [expr {$end - 1}]]
        set row [dict get $opts $o]
        set v [ztk::langopt::fixed [dict get $w command] $o]
        if {$v eq ""} { set v [langOptExample $o $sec] }
        if {$v eq ""} { set v [ztk::langopt::default [ztk::langopt::kind [lindex $row 3]] [lindex $row 3]] }
        # The pane of the search panel makes the same block
        # (z::paneLangFile).
        set meta [dict filter $w key command kind type zig c c_options go go_options rust rust_options]
        dict set paneOpts $slug w $meta
        dict set paneOpts $slug opts $o [list [ztk::langopt::pack $row] $v]
        set tabs [list Tcl [langOptTcl $w $o $v]]
        foreach lang {C Zig Go Rust} {
            lappend tabs $lang [langOptBlock [string tolower $lang] $w $row $v]
        }
        set tkc [ztk::langopt::tkcode $o $v]
        if {$tkc ne ""} { lappend tabs "Tk C API" [langPre c $tkc] }
        append out [string range $body $at [expr {$end - 1}]] \
            "<p class=\"ref-sg\">Set and get</p>" [langTabs sg$slug$k $tabs]
        set at $end
    }
    append out [string range $body $at end]
    return $out
}

# The first value of the option O in the examples of the section SEC,
# else in its pictures, or "". A value with a substitution, such as $bw,
# does not count. When the example reads the option back with cget, the
# list has the result too, such as {2.5 3.0}: the block shows that result
# (ztk#1868, tools/setget-langs.tcl). An example with another command,
# such as an insert before `-endline`, gives a value that needs that
# command: the block has no such command, so it takes the next example.
proc z::langOptExample {o sec} {
    foreach {- code} [regexp -all -inline {<pre class="ref-ex"><code>(.*?)</code></pre>} $sec] {
        set lines [split [unesc [regsub -all {<[^>]+>} $code ""]] \n]
        set cmds [lmap line $lines {expr {[regexp {^[%>] (.*)$} $line -> c] && ![catch {llength $c}] ? $c : [continue]}}]
        if {[llength [lsearch -all -inline -not -regexp $cmds {^\S+ (cget|configure) |^\S+ \.\S+( |$)}]]} { continue }
        set k 0
        foreach line $lines {
            incr k
            if {![regexp {^[%>] (.*)$} $line -> c] || [catch {llength $c}]} { continue }
            set i [lsearch -exact $c $o]
            if {$i < 2 || $i % 2 != 0 || $i + 1 >= [llength $c]} { continue }
            set val [lindex $c $i+1]
            if {[regexp {[$\[]} $val]} { continue }
            set p [lindex $c [expr {[lindex $c 1] eq "configure" ? 0 : 1}]]
            # A later line `> P cget O`, and its result on the next line.
            for {set j $k} {$j + 1 < [llength $lines]} {incr j} {
                set after [lindex $lines $j+1]
                if {[regexp {^[%>] (.*)$} [lindex $lines $j] -> n] && ![catch {llength $n}] && $n eq [list $p cget $o] && ![regexp {^[%>] } $after]} {
                    return [list $val $after]
                }
            }
            return [list $val]
        }
    }
    foreach {- code} [regexp -all -inline {<code>([^<]*)</code></span>} $sec] {
        set c [unesc $code]
        if {![catch {llength $c}] && [llength $c] == 2 && [lindex $c 0] eq $o && [lindex $c 1] ne ""} { return [list [lindex $c 1]] }
    }
    return ""
}

# The Tcl tab of the block of the option O with the value V.
proc z::langOptTcl {w o v} {
    set lines {}
    foreach {mark text} [ztk::langopt::tcl $w $o $v] {
        switch -- $mark {
            "" { lappend lines [esc $text] }
            "#" { lappend lines "<span class=\"ref-c\">[esc $text]</span>" }
            default { lappend lines "<span class=\"ref-p\">[esc "$mark "]</span>[esc $text]" }
        }
    }
    return "<pre class=\"ref-ex ref-sg-ex\"><code>[join $lines \n]</code></pre>"
}

# The tab of LANG of the block of the option ROW (a row of the options of
# langs.json) with the value V. A gap of the binding goes into langGaps.
proc z::langOptBlock {lang w row v} {
    variable langGaps
    lassign [ztk::langopt::code $lang $w $row $v] kind text gap
    if {$kind eq "pre"} { return [langPre $lang $text] }
    if {$gap ne ""} {
        dict set langGaps [list [dict get $w command] [lindex $row 0] [dict get {c C zig Zig go Go rust Rust} $lang]] $gap
    }
    return "<p class=\"ref-p lang-none\">$text</p>"
}

# The gaps of the bindings that the blocks "Set and get" found
# (z::langOptBlock) must be the rows of docs/dev/binding-gaps.md: a new
# gap is a bug of a binding, and the build names it.
proc z::langGapsCheck {} {
    variable langGaps
    if {![info exists langGaps]} { return }
    set have [dict create]
    foreach {- w o l g} [regexp -all -inline -line {^\| `([^`]+)` \| `([^`]+)` \| ([A-Za-z]+) \| (.+?) \|$} [fm::read docs/dev/binding-gaps.md]] {
        dict set have [list $w $o $l] $g
    }
    set rows {}
    dict for {key g} $langGaps {
        lassign $key w o l
        if {![dict exists $have $key]} { lappend rows "| `$w` | `$o` | $l | $g |" }
    }
    dict for {key g} $have {
        if {![dict exists $langGaps $key]} { lappend rows "gone: [join $key { }]" }
    }
    if {[llength $rows]} {
        error "docs/dev/binding-gaps.md differs from the gaps of the bindings:\n[join $rows \n]"
    }
}

# The code of the example TEXT (the plain text of the Tcl example) in
# LANG, or a note when it has no form in LANG.
proc z::langOptOne {lang w opts text isErr} {
    set name [dict get {c C zig Zig go Go rust Rust} $lang]
    set note "<p class=\"ref-p lang-none\">This example has no $name form: [esc $name] sets an option as a field of the native API, and"
    # The lines: the commands (with % or >) and the results.
    set cmds {}
    set results {}
    foreach line [split [string trim $text] \n] {
        if {[regexp {^[%>] (.*)$} $line -> c]} { lappend cmds $c } else { lappend results $line }
    }
    if {![llength $cmds] || [catch {set first [lindex $cmds 0]; llength $first}]} {
        return "$note the example is not a create with options.</p>"
    }
    set first [lindex $cmds 0]
    if {[lindex $first 0] ne [dict get $w command] || [llength $first] % 2} {
        return "$note the example is not a create with options.</p>"
    }
    set path [lindex $first 1]
    set lines {}
    set sets {}
    foreach {o v} [lrange $first 2 end] {
        if {![dict exists $opts $o]} {
            if {$isErr} { return "<p class=\"ref-p lang-none\">In [esc $name], this error can not happen: the options are fields, and the compiler refuses a field <code>[esc $o]</code>.</p>" }
            return "$note <code>[esc $o]</code> is no field of the native API: use <code>configure</code> and <code>cget</code> with the name of the option.</p>"
        }
        set f [ztk::langopt::field $lang [dict get $opts $o] $v]
        if {$f eq ""} {
            if {$isErr} { return "<p class=\"ref-p lang-none\">In [esc $name], this error can not happen: the field of <code>[esc $o]</code> has the type <code>[esc [ztk::langopt::type $lang [dict get $opts $o]]]</code>, and the compiler refuses the value <code>[esc $v]</code>.</p>" }
            return "$note the value <code>[esc $v]</code> of <code>[esc $o]</code> has no form of the field.</p>"
        }
        lappend sets $f
    }
    set t [dict get $w type]
    set var [string tolower [string index $t 0]][string range $t 1 end]
    set kind [dict get $w kind]
    if {$isErr} {
        set msg [string trim [lindex $results 0]]
        lappend lines {*}[ztk::langopt::create $lang $w $var $sets 1 $msg]
        return [langPre $lang [join $lines \n]]
    }
    lappend lines {*}[ztk::langopt::create $lang $w $var $sets 0 ""]
    set r 0
    foreach c [lrange $cmds 1 end] {
        # A line that is no list, such as a script with braces, is not a
        # call of the widget either.
        if {[catch {lindex $c 0} head] || $head ne $path} { return "$note a line of the example is not a call of the widget.</p>" }
        switch -- [lindex $c 1] {
            configure {
                set s {}
                foreach {o v} [lrange $c 2 end] {
                    if {![dict exists $opts $o]} { return "$note <code>[esc $o]</code> is no field of the native API.</p>" }
                    set f [ztk::langopt::field $lang [dict get $opts $o] $v]
                    if {$f eq ""} { return "$note the value <code>[esc $v]</code> of <code>[esc $o]</code> has no form of the field.</p>" }
                    lappend s $f
                }
                lappend lines [ztk::langopt::setLine $lang $w $var $s]
            }
            cget {
                set o [lindex $c 2]
                if {![dict exists $opts $o]} { return "$note <code>[esc $o]</code> is no field of the native API.</p>" }
                set res [lindex $results $r]
                incr r
                lappend lines {*}[ztk::langopt::getLines $lang $w $var [dict get $opts $o] $res]
            }
            default { return "$note <code>[esc [lindex $c 1]]</code> is a command of the widget, not an option.</p>" }
        }
    }
    return [langPre $lang [join $lines \n]]
}

# The script of the tab groups. The pages of the reference get no hook
# html, so it comes here. z::html adds it to the other pages.
proc z::langScript {p body} {
    if {[string match reference/* $p] && ![string match *assets/tabs.js* $body]} {
        append body "\n<script src=\"[root $p]assets/tabs.js\" defer></script>"
    }
    return $body
}

# The indices of the synopsis of a page: the block ref-syn of a page of
# the reference, or the first code block after the heading Synopsis of a
# page of commands/. An empty list for none.
proc z::langSynAt {body} {
    if {[regexp -indices {<pre class="ref-syn"><code>.*?</code></pre>} $body m]} { return $m }
    if {[regexp -indices {>Synopsis</h2>} $body h] &&
        [regexp -indices -start [lindex $h 1] {<pre[^>]*><code[^>]*>.*?</code></pre>} $body m]} { return $m }
    return {}
}

# A page of a command that does not make a widget, such as reference/pack/
# or commands/toast/: the synopsis gets each call with the command as the
# first word of its head.
proc z::langCmd {p slug cmd body} {
    set found {}
    dict for {name d} [langCallIndex] {
        if {[lindex [dict get $d head] 0] eq $cmd} { lappend found $d }
    }
    return [langFound $p $slug $found $body]
}

# Puts the calls of the list FOUND as the tabs C, Zig, Go, and Rust after
# the tab Tcl of the synopsis.
proc z::langFound {p group found body} {
    if {![llength $found]} { return $body }
    set m [langSynAt $body]
    if {![llength $m]} { return $body }
    set tabs [list Tcl [string range $body {*}$m]]
    foreach {name lang} {C c Zig zig Go go Rust rust} {
        set lines {}
        foreach d $found { if {[dict exists $d $lang]} { lappend lines [dict get $d $lang] } }
        if {[llength $lines]} { lappend tabs $name [langPre $lang [join $lines \n]] }
    }
    if {[llength $tabs] == 2} { return $body }
    set body [string replace $body {*}$m [langTabs syn[string map {/ - :: -} $group] $tabs]]
    return [langScript $p $body]
}

# The call that makes the widget W in the language LANG, with the fields
# of the options as words in capitals, as in the synopsis of Tcl.
proc z::langCall {lang w} {
    set t [dict get $w type]
    set v [string tolower [string index $t 0]][string range $t 1 end]
    switch -- $lang {
        c {
            set k [dict get $w kind]
            return "[dict get $w c_options] opts = {\n    .FIELD = VALUE,\n    ...\n};\nztk_widget $k;\nint rc = [dict get $w c](ui, parent, &opts, &$k);"
        }
        zig { return "const $v = try [dict get $w zig](&ui, parent, .{\n    .FIELD = VALUE,\n    ...\n});" }
        go { return "$v, err := [dict get $w go](parent, [dict get $w go_options]{\n    Field: VALUE,\n    ...\n})" }
        rust { return "let $v = [dict get $w rust](&parent, [dict get $w rust_options] {\n    field: VALUE,\n    ..Default::default()\n})?;" }
    }
}

# The signatures of each call of src/api/calls.zig in each language, from
# the generated bindings: a dict NAME -> {head HEAD on ON zig .. c .. go ..
# rust ..}. ON is the list of the widget commands of `.on`.
proc z::langCallIndex {} {
    variable langCalls
    if {[info exists langCalls]} { return $langCalls }
    set langCalls {}
    foreach {- name head on} [regexp -all -inline {Call\(\.\{ \.name = "([a-z0-9_]+)", \.head = &\.\{ ?([^\}]*)\}(?:, \.on = &\.\{ ?([^\}]*)\})?} [fm::read src/api/calls.zig]] {
        dict set langCalls $name head [regexp -all -inline {[^", ]+} $head]
        dict set langCalls $name on [regexp -all -inline {[^", ]+} $on]
    }
    # The first line of each function, by its name and the open paren.
    set sigs {}
    foreach {lang dir pat re} {
        zig src/api Widget.zig {^pub fn ([a-zA-Z0-9]+\()}
        zig src/api Ui.zig {^pub fn ([a-zA-Z0-9]+\()}
        c bindings/c/ztk *.h {^int (ztk_[a-z0-9_]+\()}
        go bindings/go *_gen.go {^func \([a-z]+ \*?(?:Widget|App)\) ([A-Za-z0-9]+\()}
        rust bindings/rust/src/calls *.rs {^    pub fn ([a-z0-9_]+\()}
    } {
        foreach f [fm::files $dir] {
            if {![string match $pat [lindex [split $f /] end]]} continue
            foreach line [split [fm::read $f] \n] {
                if {[regexp $re $line -> key]} {
                    dict set sigs $lang $key [string trimright [string trim $line] " \{"]
                }
            }
        }
    }
    dict for {name d} $langCalls {
        set parts [split $name _]
        set lower [lindex $parts 0]
        foreach x [lrange $parts 1 end] { append lower [string totitle $x] }
        set upper [string totitle [string index $lower 0]][string range $lower 1 end]
        foreach {lang key} [list zig ${lower}( c ztk_${name}( go ${upper}( rust ${name}(] {
            if {[dict exists $sigs $lang $key]} { dict set langCalls $name $lang [dict get $sigs $lang $key] }
        }
    }
    return $langCalls
}

# The `set` (WHICH set) or the getters (WHICH get) of the kind of the
# widget W in each language: a dict LANG -> line, from the generated code
# of the kind.
proc z::langKind {w which} {
    set k [dict get $w kind]
    set t [dict get $w type]
    set out {}
    if {$which eq "set"} {
        dict set out zig "pub fn set(h: ztk.$t, opts: ztk.$t.Options) Error!void"
        set re(c) "^int ztk_${k}_set\\("
        set re(go) "^func \\(x $t\\) Set\\("
        set re(rust) {^    pub fn set\(}
    } else {
        dict set out zig "pub fn get(h: ztk.$t, comptime field: ztk.$t.Field) Error!ztk.$t.Value(field)"
        set re(c) "^int ztk_${k}_get_"
        set re(go) "^func \\(x $t\\) Get"
        set re(rust) {^    pub fn get_}
    }
    foreach {lang f} [list c bindings/c/ztk/$k.h go bindings/go/${k}_gen.go rust bindings/rust/src/widgets/$k.rs] {
        if {[catch {fm::read $f} text]} continue
        set lines {}
        foreach line [split $text \n] {
            if {[regexp $re($lang) $line]} { lappend lines [string trimright [string trim $line] " \{"] }
        }
        if {[llength $lines]} { dict set out $lang [join $lines \n] }
    }
    return $out
}

# The native methods of the kind of the widget W for the subcommand SUB,
# in each language: a dict LANG -> lines. A method is the subcommand of its
# name: SUB, SUBed, SUB_X, or X_SUB, such as ztk_notebook_set_tab for tab.
proc z::langNative {w sub} {
    set k [dict get $w kind]
    set t [dict get $w type]
    if {[catch {fm::read bindings/c/ztk/$k.h} h]} { return {} }
    set ms {}
    foreach {- m} [regexp -all -inline -line "^int ztk_${k}_(\\w+)\\(" $h] {
        if {$m in {create set} || [string match get_* $m]} continue
        if {$m eq $sub || $m eq "${sub}ed" || [string match ${sub}_* $m] || [string match *_$sub $m]} { lappend ms $m }
    }
    if {![llength $ms]} { return {} }
    set out {}
    foreach {lang f fmt} [list c bindings/c/ztk/$k.h {^int ztk_%s_%s\(} \
            zig src/api/widgets/$k.zig {^    pub fn %2$s\(} \
            go bindings/go/${k}_gen.go {^func \(x %3$s\) %4$s\(} \
            rust bindings/rust/src/widgets/$k.rs {^    pub fn %2$s\(}] {
        if {[catch {fm::read $f} text]} continue
        set lines {}
        foreach m $ms {
            set parts [split $m _]
            set camel [lindex $parts 0]
            foreach x [lrange $parts 1 end] { append camel [string totitle $x] }
            set name [expr {$lang eq "zig" ? $camel : $m}]
            set re [format $fmt $k $name $t [string totitle [string index $camel 0]][string range $camel 1 end]]
            foreach line [split $text \n] {
                if {[regexp $re $line]} { lappend lines [string trimright [string trim $line] " \{"]; break }
            }
        }
        if {[llength $lines]} { dict set out $lang [join $lines \n] }
    }
    return $out
}

# A page of a subcommand, such as reference/canvas/create/: the synopsis
# gets the calls of the native API in each language. A call matches with
# the head {CMD SUB} or {CMD $w SUB}, or with {$w SUB} when its name starts
# with the kind of the widget or its `.on` names the command. `configure`
# and `cget` of a widget get the `set` and the getters of its kind.
proc z::langSub {p slug sub body} {
    variable langWidgets
    set cmd [string map {ttk- ttk:: ztk- ztk::} $slug]
    set pres [list [string map {- _ ::  _} $slug]_]
    if {[dict exists $langWidgets $cmd]} { lappend pres [dict get $langWidgets $cmd kind]_ }
    set found {}
    if {[dict exists $langWidgets $cmd]} {
        set w [dict get $langWidgets $cmd]
        if {$sub in {configure cget}} {
            lappend found [langKind $w [expr {$sub eq "configure" ? "set" : "get"}]]
        }
        set native [langNative $w $sub]
        if {[dict size $native]} { lappend found $native }
    }
    dict for {name d} [langCallIndex] {
        set head [dict get $d head]
        set ok [expr {[lindex $head 0] eq $cmd && ([lindex $head 1] eq $sub ||
            ([lindex $head 1] eq {$w} && [lindex $head 2] eq $sub))}]
        if {!$ok && [lindex $head 0] in {$w $1} && [lindex $head 1] eq $sub} {
            if {$cmd in [dict get $d on]} { set ok 1 }
            foreach pre $pres { if {[string match $pre* $name]} { set ok 1 } }
        }
        if {$ok} { lappend found $d }
    }
    return [langFound $p $slug-$sub $found $body]
}

proc z::langPre {lang code} {
    return "<pre class=\"ref-syn\"><code class=\"language-$lang\">[esc $code]</code></pre>"
}

# The tabs of a group of the languages of ztk (one with Zig): the tab C
# of the C binding of ztk shows as "C (ztk)", so no reader takes it for
# the Tk C API, and a group with no tab "Tk C API" gets one with the
# note that no call matches (ztk#2468).
proc z::tkcTabs {tabs} {
    if {"Zig" ni [dict keys $tabs]} { return $tabs }
    set out {}
    foreach {name html} $tabs { lappend out [expr {$name eq "C" ? "C (ztk)" : $name}] $html }
    if {"Tk C API" ni [dict keys $tabs]} {
        lappend out "Tk C API" "<p class=\"ref-p lang-none\">No call of the Tk C API matches this example.</p>"
    }
    return $out
}

# A tab group with the name GROUP and the tabs of the list NAME HTML ...
# The first tab is open with no script.
proc z::langTabs {group tabs} {
    set g "<div class=\"tabs ref-langs\">"
    set k 0
    foreach {name html} [tkcTabs $tabs] {
        set key $group-$k
        append g "<input type=\"radio\" name=\"$group\" id=\"$key\" data-tab=\"$name\"[expr {$k == 0 ? " checked" : ""}]><label for=\"$key\">$name</label><div class=\"tab\">$html</div>"
        incr k
    }
    return "$g</div>"
}

# ---- html

proc z::html {page body} {
    variable pg
    set p [dict get $page page]
    set src [dict get $page src]
    set body [refHtml $p $body]
    set body [why $p $body]
    if {![dict exists $pg $p]} { dict set pg $p [dict create marks {} holes {} scripts {}] }
    # The holes of the markers.
    set holes [dict get $pg $p holes]
    set out ""
    set at 0
    foreach {m n} [regexp -all -inline -indices {<p>FMZHOLE(\d+)</p>\n?} $body] {
        append out [string range $body $at [expr {[lindex $m 0] - 1}]] [lindex $holes [string range $body {*}$n]]
        set at [expr {[lindex $m 1] + 1}]
    }
    set body $out[string range $body $at end]
    # The holes inside a line, such as the time of an unreleased entry.
    set out ""
    set at 0
    foreach {m n} [regexp -all -inline -indices {FMZHOLE(\d+) ?} $body] {
        append out [string range $body $at [expr {[lindex $m 0] - 1}]] [lindex $holes [string range $body {*}$n]]
        set at [expr {[lindex $m 1] + 1}]
    }
    set body $out[string range $body $at end]
    set body [tabs $src $body]
    set body [langs $p $body]
    # The window around a shot of an example (build-docs.py example_shots).
    set out ""
    set at 0
    foreach {m path name} [regexp -all -inline -indices {<img src="([^"]*assets/shots/)([a-z0-9-]+)-light\.png"[^>]*>} $body] {
        set img [string range $body {*}$m]
        set path [string range $body {*}$path]
        set name [string range $body {*}$name]
        append out [string range $body $at [expr {[lindex $m 0] - 1}]]
        set at [expr {[lindex $m 1] + 1}]
        if {![isfile examples/$name.tcl]} { append out $img; continue }
        set text [fm::read examples/$name.tcl]
        # A title with a variable, as `wm title . "ttk widgets: $theme theme"`.
        set t ""
        set pos 0
        foreach {vm v} [regexp -all -inline -indices {\$(\w+)} $text] {
            set var [string range $text {*}$v]
            append t [string range $text $pos [expr {[lindex $vm 0] - 1}]]
            append t [expr {[regexp "\\mset $var (\\w+)" $text -> val] ? $val : "\$$var"}]
            set pos [expr {[lindex $vm 1] + 1}]
        }
        append t [string range $text $pos end]
        set dark ""
        if {[expr {[shotFile $name-dark.png] ne ""}]} {
            set dark "<source srcset=\"$path$name-dark.png\" media=\"(prefers-color-scheme: dark)\">"
        }
        append out "<span class=\"ld-win ld-shot\">[titlebar [wtitle $t $name]]<picture>$dark$img</picture></span>"
    }
    set body $out[string range $body $at end]
    # The placeholders of a heading that is one synopsis in code.
    set out ""
    set at 0
    foreach {m a t b} [regexp -all -inline -indices {(<h3[^>]*><code>)([^<]*)(</code></h3>)} $body] {
        append out [string range $body $at [expr {[lindex $t 0] - 1}]] [synopsis [unesc [string range $body {*}$t]]]
        set at [expr {[lindex $t 1] + 1}]
    }
    set body $out[string range $body $at end]
    if {[string match docs/platforms/* $src]} { set body [onpage $body] }
    # The script of the tab groups and of the menu of the language: it
    # opens the same tab in each group, and keeps it for the next page. A
    # page with code and no group gets it too, so the menu is on each page
    # with code (tests/site-langs.tcl).
    if {[string first {class="tabs} $body] >= 0 || [string first {class="language-} $body] >= 0} {
        append body "\n<script src=\"[root $p]assets/tabs.js\" defer></script>"
    }
    return $body
}

# A tab group (build-docs.py tabs): a radio input selects a tab, so the
# group works with no script. assets/tabs.js selects the same name in
# each group of the site.
proc z::tabs {src body} {
    variable groups
    if {![info exists groups]} { set groups 0 }
    set out ""
    set at 0
    while {[set s [string first "\x01tabs\x01" $body $at]] >= 0} {
        set e [string first "\x01endtabs\x01" $body $s]
        if {$e < 0} { error "$src: a <!-- tabs --> line has no <!-- end tabs -->" }
        append out [string range $body $at [expr {$s - 1}]]
        set inner [string range $body [expr {$s + 6}] [expr {$e - 1}]]
        incr groups
        set parts [split [string map [list "\x01tab\x01" \x02] $inner] \x02]
        if {[string trim [lindex $parts 0]] ne "" || [llength $parts] < 2} {
            error "$src: <!-- tabs --> needs a <!-- tab: NAME --> line first"
        }
        set g "<div class=\"tabs\">"
        set k 0
        set named {}
        foreach part [lrange $parts 1 end] {
            set i [string first \x01 $part]
            lappend named [string range $part 0 [expr {$i - 1}]] [string range $part [expr {$i + 1}] end]
        }
        foreach {name content} [tkcTabs $named] {
            set key tabs$groups-$k
            set checked [expr {$k == 0 ? " checked" : ""}]
            append g "\n<input type=\"radio\" name=\"tabs$groups\" id=\"$key\" data-tab=\"$name\"$checked><label for=\"$key\">$name</label><div class=\"tab\">$content</div>"
            incr k
        }
        append out "$g</div>"
        set at [expr {$e + 9}]
    }
    append out [string range $body $at end]
    if {[string first \x01 $out] >= 0} {
        error "$src: a <!-- tabs -->, <!-- tab: -->, or <!-- end tabs --> line has no pair"
    }
    return $out
}

# A page of a platform section: the class "pf" for its spacing, and a
# list "On this page" of its h2 headings after the first paragraph, when
# it has four or more.
proc z::onpage {body} {
    set heads {}
    foreach {- id text} [regexp -all -inline {<h2 id="([^"]*)">((?:[^<]|<(?!/h2>))*)</h2>} $body] {
        lappend heads $id [regsub -all {<[^>]*>} $text ""]
    }
    if {[llength $heads] >= 8} {
        set items ""
        foreach {a t} $heads { append items "<li><a href=\"#$a\">$t</a></li>" }
        set nav "<nav class=\"onpage\" aria-label=\"On this page\"><b>On this page</b><ul>$items</ul></nav>\n"
        set i [string first </p> $body]
        if {$i >= 0} {
            set body "[string range $body 0 [expr {$i + 3}]]\n$nav[string range $body [expr {$i + 4}] end]"
        } else {
            set body $nav$body
        }
    }
    return "<div class=\"pf\">$body</div>"
}

# ---- head

proc z::head {page} {
    variable pg
    set p [dict get $page page]
    if {![dict exists $pg $p]} { return "" }
    set root [root $p]
    set out ""
    foreach name {live showcase tabs toys} {
        if {[dict exists [dict get $pg $p scripts] $name]} {
            append out "<script type=\"module\" src=\"${root}assets/$name.js\"></script>\n"
        }
    }
    return $out
}

# ---- files

proc z::files {} {
    variable redirects
    variable toys
    set out {}
    set all $redirects
    foreach folder {tasks stage2-tasks} {
        foreach f [fm::files docs/dev/$folder] {
            if {[regexp "^docs/dev/$folder/(\\d\[^/\]*)\\.md\$" $f -> stem]} {
                dict set all $folder/$stem/ https://github.com/beetlebugorg/ztk/blob/main/$f
            }
        }
    }
    dict for {old new} $all {
        if {![string match https:* $new]} {
            set frag ""
            regexp {^([^#]*)#(.*)$} $new -> new frag
            set new "[rel $old $new][expr {$frag eq "" ? "" : "#$frag"}]"
        }
        set t [esc $new]
        lappend out ${old}index.html "<!doctype html><meta charset=\"utf-8\"><title>Moved</title><meta http-equiv=\"refresh\" content=\"0; url=$t\"><link rel=\"canonical\" href=\"$t\"><a href=\"$t\">This page moved.</a>\n"
    }
    lappend out index.html [fillHeader [landing] "" ""] .nojekyll ""
    lappend out assets/ztk-lang.tcl [paneLangFile]
    # The page of the web build (tools/site-prepare.tcl writes it as
    # zig-out/fm/play.html), with its top bar.
    if {[fm::kind zig-out/fm/play.html] eq "file"} {
        # The page gets the script of the color theme and kit/bb.js, as
        # each other page: the theme button of the top bar needs them.
        variable themeHead
        set html [fillHeader [fm::read zig-out/fm/play.html] ../ ""]
        if {[string first assets/kit/bb.js $html] < 0} {
            set i [string first </head> $html]
            set html "[string range $html 0 [expr {$i - 1}]][string map {{src="assets/} {src="../assets/}} $themeHead]\n[string range $html $i end]"
        }
        lappend out play/index.html $html
    }
    variable apps
    dict for {name app} $apps { lappend out [dict get $app page]index.html [fillHeader [appPage $name] [rel [dict get $app page] ""] ""] }
    return $out
}

# The script of assets/ztk-lang.tcl: it sets ztk::search::langCode, the
# first example of each widget page in C, Zig, Go, and Rust, as HTML.
# The pane of the search panel shows it in the language of the menu
# (docs/site/search-ext.tcl).
proc z::paneLangFile {} {
    variable paneLang
    variable paneOpts
    return "# The examples of the pane in each language (z::paneLangFile of docs/site/fm/ztk.tcl).\nset ztk::search::langCode [list $paneLang]\n# The options of each widget page, for the block \"Set and get\" (ztk::langopt).\nset ztk::search::optCode [list $paneOpts]\n"
}

# The apps of the site that run from a bundle (build-docs.py APPS): the
# bundle is apps/NAME/ (tools/site-prepare.tcl of ztk), and the still
# picture is NAME-live of assets/shots. Each app has a page of its own
# that it fills, with a link back.
namespace eval z {
    variable apps {
        observe {
            alt "The observe panel of a made-up program: a toolbar, tiles of the event loop, memory, and the network, the list of views, a table of the interpreters and threads with sparklines, and a timeline at the bottom."
            page observe/app/
            title "The observe panel, live (made-up data)"
            description "The model of the observe panel of ztk as one WebAssembly file, with made-up data, in the whole window."
            back observe/live/
            backTitle "The observe panel, live"
            link "Open the live panel"
        }
        vector {
            alt "The Vector drawing tool: a column of tools, rulers, a page with a grid and a drawing of a sunset over a lake, the panel of properties, and a console."
            page vector/app/
            title "Vector, live"
            description "The sample app of the canvas of ztk as one WebAssembly file: a drawing tool with snaps, guides, rulers, undo, and files in the browser."
            back widgets/canvas/
            backTitle "Canvas"
            link "Open Vector, live"
        }
    }
}

# `<!-- app: NAME; size: WxH -->`: the still picture of the app at W by H,
# a link to the page of the app, with a link under it (build-docs.py
# app_figure).
proc z::appFigure {p name w h} {
    variable apps
    if {![dict exists $apps $name]} { error "$p: no app $name in the apps of ztk.tcl" }
    set app [dict get $apps $name]
    set root [root $p]
    set href $root[dict get $app page]
    set alt [esc [dict get $app alt]]
    return "<figure class=\"app-link\"><a href=\"$href\"><picture><source srcset=\"${root}assets/shots/$name-live-dark.png\" media=\"(prefers-color-scheme: dark)\"><img src=\"${root}assets/shots/$name-live-light.png\" width=\"$w\" height=\"$h\" alt=\"$alt\"></picture></a><figcaption><a href=\"$href\">[esc [dict get $app link]]</a></figcaption></figure>\n"
}

# The page of the app NAME that fills the window (build-docs.py
# app_page): a skip link, the top bar of the site, a bar with a link back
# and the title, the stage of assets/app.js, which shows the still picture
# until the first frame, and a footer of one line (ztk#2337).
proc z::appPage {name} {
    variable apps
    variable site
    set app [dict get $apps $name]
    set page [dict get $app page]
    set root [rel $page ""]
    set title [esc [dict get $app title]]
    set desc [esc [dict get $app description]]
    set alt [esc [dict get $app alt]]
    return "<!doctype html>
<html lang=\"en\">
<head>
<meta charset=\"utf-8\">
<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">
<title>$title · ztk</title>
<meta name=\"description\" content=\"$desc\">
<link rel=\"canonical\" href=\"[esc $site$page]\">
<meta property=\"og:type\" content=\"website\"><meta property=\"og:site_name\" content=\"beetlebug\"><meta property=\"og:title\" content=\"$title · ztk\">
<meta property=\"og:description\" content=\"$desc\">
<meta property=\"og:url\" content=\"[esc $site$page]\"><meta property=\"og:image\" content=\"${site}assets/social.png\">
<meta property=\"og:image:width\" content=\"2400\"><meta property=\"og:image:height\" content=\"1260\"><meta property=\"og:image:alt\" content=\"ztk: Modern Tk for every screen.\"><meta name=\"twitter:card\" content=\"summary_large_image\">
<link rel=\"icon\" href=\"${root}assets/mascot/lamplighter-badge.svg\" type=\"image/svg+xml\">
<link rel=\"preload\" href=\"${root}assets/kit/fonts/Inter-Regular-Latin1.woff2\" as=\"font\" type=\"font/woff2\" crossorigin><link rel=\"preload\" href=\"${root}assets/kit/fonts/Inter-Bold-Latin1.woff2\" as=\"font\" type=\"font/woff2\" crossorigin><link rel=\"stylesheet\" href=\"${root}assets/kit/bb.css\"><link rel=\"stylesheet\" href=\"${root}assets/site.css\"><link rel=\"stylesheet\" href=\"${root}assets/ember.css\">
<script type=\"module\" src=\"${root}assets/app.js\"></script>
<script src=\"${root}assets/kit/bb.js\" defer></script>
</head>
<body class=\"app-body\">
<a class=\"skip\" href=\"#content\">Skip to the content</a>
<main class=\"app-page\" id=\"content\" data-app=\"$name\">
<div class=\"ap-bar\"><a href=\"$root[dict get $app back]\">&larr; [esc [dict get $app backTitle]]</a><h1>$title</h1></div>
<div class=\"ap-stage\"><picture class=\"ap-still\"><source srcset=\"${root}assets/shots/$name-live-dark.png\" media=\"(prefers-color-scheme: dark)\"><img src=\"${root}assets/shots/$name-live-light.png\" alt=\"$alt\"></picture><p class=\"ap-note\" role=\"status\">The live app starts. It needs JavaScript and WebAssembly.</p></div>
</main>
</body>
</html>
"
}

# `<!-- mascot -->`: the download cards of the mascot page (build-docs.py
# mascot_cards): for each SVG of docs/site/mascot, the picture, a link to
# the SVG, and a PNG of a size that the reader selects.
proc z::mascotCards {p} {
    set root [root $p]
    set cards ""
    foreach {name title} {lamplighter "The lamplighter" lamplighter-badge "The badge"} {
        set svg ${root}assets/mascot/$name.svg
        set sizes ""
        foreach n {16 32 48 64 128 256 512 1024 2048} {
            append sizes "<option value=\"$n\"[expr {$n == 512 ? " selected" : ""}]>$n px</option>"
        }
        append cards "<figure class=\"mascot-card\" data-svg=\"$svg\" data-name=\"$name\"><img src=\"$svg\" width=\"192\" height=\"192\" alt=\"[esc $title]: a figure in a blue cloak and a dark hat, with a flame on a pole\"><figcaption><strong>[esc $title]</strong> <a href=\"$svg\" download>SVG</a> <label>PNG <select aria-label=\"The size of the PNG\">$sizes</select></label> <button type=\"button\">Download PNG</button></figcaption></figure>"
    }
    return "<div class=\"mascot-cards\">$cards</div><script type=\"module\" src=\"${root}assets/mascot/mascot.js\"></script>\n"
}

# The landing page: docs/site/index.html with its live examples.
proc z::landing {} {
    variable toys
    set html [fm::read docs/site/index.html]
    # The tablet of the hero: only with its picture from the iPad Simulator.
    if {[shotFile ios-ipad-toy-lamplighter-light.png] eq ""} {
        regsub {\n *<div class="hl-tablet">.*?</div>} $html "" html
    } elseif {[shotFile ios-ipad-toy-lamplighter-dark.png] eq ""} {
        regsub -all {<source srcset="assets/shots/ios-ipad-[^"]*"[^>]*>} $html "" html
    }
    set hero [dict create name hero id live-hero alt "The window of the snippet: a greeting form, a scale that drives a progress bar, and a switch" \
        still 1 shot [expr {[shotFile widget-hero-light.png] ne ""}]]
    set fig [string map {{class="live-demo"} {class="live-demo stack"}} [live "" $hero [fm::read docs/site/hero.tcl]]]
    set html [string map [list "<!-- live: hero -->" $fig] $html]
    foreach {- name} [regexp -all -inline {<!-- live: (toy-[a-z]+) -->} $html] {
        set g [toy docs/site/index.html [string range $name 4 end]]
        set meta [dict create name $name id live-$name alt "The toy [string range $name 4 end] before it runs" still 1 \
            shot [expr {[shotFile widget-$name-light.png] ne ""}]]
        set html [string map [list "<!-- live: $name -->" [live "" $meta [dict get $g code]]] $html]
    }
    set html [regsub {</head>} $html "<script type=\"module\" src=\"assets/live.js\"></script>\n</head>"]
    if {[string first {data-name="toy-} $html] >= 0} {
        set html [regsub {</head>} $html "<script type=\"module\" src=\"assets/toys.js\"></script>\n</head>"]
    }
    # The color theme (build-docs.py theme).
    variable themeHead
    set i [string first </head> $html]
    return "[string range $html 0 [expr {$i - 1}]]$themeHead\n[string range $html $i end]"
}

# ---- link

# A link to a widget of the reference (docs/reference/NAME.tcl) goes to
# its page. A link to the web build (play/) stays as it is.
proc z::link {page href} {
    variable site
    set src [dict get $page src]
    # The web build (play/) is not part of this build, as in a build of
    # build-docs.py with no --live: the link keeps its URL.
    if {[string match ${site}play/* $href]} { return $href }
    if {$src eq "" || [regexp {^[a-z][a-z0-9+.-]*:|^#|^/} $href]} { return "" }
    set frag ""
    regexp {^([^#]*)(#.*)?$} $href -> href frag
    if {[regexp {^docs/reference/([A-Za-z0-9_-]+)\.tcl$} [resolve $src $href] -> name] && $name ne "_settings" && [isfile docs/reference/$name.tcl]} {
        return "[rel [dict get $page page] reference/$name/]$frag"
    }
    # A picture that the build makes is in zig-out/fm/shots/, not in
    # docs/site/shots/.
    if {[regexp {^docs/site/shots/([^/]+)$} [resolve $src $href] -> file] && ![isfile docs/site/shots/$file] && [isfile zig-out/fm/shots/$file]} {
        return "[root [dict get $page page]]assets/shots/$file$frag"
    }
    return ""
}

# The options of a page of the reference, for the search (build-docs.py
# search_index), from the hook page, because the pages of the reference
# come from the hook pages with their HTML and get no hook html: for each <h3 id="-NAME"> with a paragraph
# after it, the anchor, the first word of the heading, and the plain text
# of the lead. The hook search adds an entry of the kind option for each.
namespace eval z { variable options {} }

proc z::options {p body} {
    variable options
    if {![string match reference/?*/* $p]} { return }
    set list {}
    foreach {m id} [regexp -all -inline -indices {<h3 id="(-[^"]+)">} $body] {
        set at [expr {[lindex $m 1] + 1}]
        set end [string first </h3> $body $at]
        if {$end < 0} { continue }
        set inner [string range $body $at [expr {$end - 1}]]
        set rest [string trimleft [string range $body [expr {$end + 5}] [expr {$end + 4000}]]]
        # The lead: <p class="ref-lead">, or the first <p> of the section
        # in the reference of ztcl a753f9a4 and later.
        if {![regexp {^<p(?: class="ref-lead")?>} $rest open]} { continue }
        set close [string first </p> $rest]
        if {$close < 0} { continue }
        set lead [string range $rest [string length $open] [expr {$close - 1}]]
        set id [unesc [string range $body {*}$id]]
        set word [lindex [plain $inner] 0]
        lappend list $id [expr {$word eq "" ? $id : $word}] [plain $lead]
    }
    if {[llength $list]} { dict set options $p $list }
}

# The plain text of HTML on one line, with no tags.
proc z::plain {html} {
    regsub -all {<[^>]*>} $html " " text
    string trim [regsub -all {\s+} [unesc $text] " "]
}

# The hook search: an entry of the kind option, with the title "COMMAND
# -OPTION", for each option of a page of a command or a subcommand.
proc z::search {index} {
    variable options
    langGapsCheck
    set more {}
    set entries {}
    foreach e [dict get $index entries] {
        set p [dict get $e page]
        # The examples of the page of a command, for "Run it here" of the
        # panel of the search page.
        if {[dict get $e kind] in {command subcommand} && [dict get $e anchor] eq "" && [dict get $e data] eq ""} {
            dict set e data [examples $p]
        }
        lappend entries $e
        if {[dict get $e kind] ni {command subcommand} || ![dict exists $options $p]} { continue }
        foreach {id word lead} [dict get $options $p] {
            lappend more [dict create kind option page $p anchor $id title "[dict get $e title] $word" line $lead data ""]
        }
        dict unset options $p
    }
    dict set index entries [concat $entries $more]
    return $index
}

# The examples of the page P of the reference (reference/SLUG/), from the
# `example` lines of the command of docs/reference/SLUG.tcl, not of its
# options: each the code, " => ", and the result, with "\n---\n" between
# them, as the panel reads them (fm::panel::runBox).
proc z::examples {p} {
    if {![regexp {^reference/([^/]+)/$} $p -> slug]} { return "" }
    if {[catch {fm::read docs/reference/$slug.tcl} text]} { return "" }
    set out {}
    set cmd ""
    foreach line [split $text \n] {
        if {$cmd eq ""} {
            if {![string match "    example *" $line]} { continue }
            set cmd [string range $line 4 end]
        } else {
            append cmd \n $line
        }
        if {![info complete $cmd]} { continue }
        if {[catch {lrange $cmd 0 2} words] || [llength $words] < 2} {
            set cmd ""
            continue
        }
        lassign $words - code want
        set code [string trim [join [lmap l [split $code \n] { regsub {^        } $l "" }] \n]]
        lappend out [expr {[llength $words] > 2 ? "$code => $want" : $code}]
        set cmd ""
    }
    join $out "\n---\n"
}

proc pages {list} { z::pages $list }
proc search {index} { z::search $index }
proc link {page href} { z::link $page $href }
proc source {page text} { z::source $page $text }
proc fence {page info text} { z::fence $page $info $text }
proc html {page body} { z::html $page $body }
proc page {page html} {
    z::options [dict get $page page] $html
    z::page $page $html
}
proc head {page} { z::head $page }
proc nav {page nav} { z::nav $page $nav }
proc files {} { z::files }
# The extension of ztk to the search panel: docs/site/search-ext.tcl, with
# its lists, as zig-out/fm/ztk-search.tcl of tools/site-prepare.tcl.
# assets/ztk-lang.tcl has the examples of the pane in each language
# (z::paneLangFile).
proc searchext {} { dict create tcl {assets/ztk-search.tcl assets/ztk-lang.tcl} }
