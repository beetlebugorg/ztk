# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Checks the docs site that tools/site.tcl builds, and the files of the
# repository that the site shows:
#
# - the rows "On" of the table of capabilities of SECURITY.md are the
#   capabilities that the ztk program turns on with no flag (allow_bits
#   of src/main.zig);
# - a link of a README.md outside docs/ goes to the URL of a page of the
#   site, not to its Markdown file, and a link to a URL of the site goes
#   to a page or a file of OUT, with its anchor, and not to a redirect;
# - each page of OUT has a title, a meta description, one <h1>, a
#   canonical link to its own URL, and a line in sitemap.xml. A redirect
#   page is not in sitemap.xml. The pages of play/ are the web build.
# - the sub-bar of each page has the links of docs/site/kit/links.tsv
#   for ztk, in order. ztcl has the same file (tools/shared.sha256), so
#   the links of both sites have the same order.
# - each tab group of a page starts with its first tab (docs/site/tabs.js
#   passes over a group with none);
# - each page links the style sheet of the site kit, assets/kit/bb.css,
#   which has the style of the top bar and the sub-bar, and the palette
#   of Ember, assets/ember.css, after site.css. The page of play/ is in
#   this check too: it has a head of its own.
# - no file of the repository names a page that moved (the list moved
#   below), outside changes/ and CHANGELOG.md, and no page of OUT links
#   to the old URL. The old URL is a redirect of docs/site/fm/ztk.tcl.
# - each option of the page of each widget of bindings/langs.json has the
#   block "Set and get" (ztk#1868), with the tabs Tcl, C, Zig, Go, and
#   Rust.
#
#   ztk --headless --allow file,channels,exec tools/site-check.tcl OUT
#
# It prints one line and exits 0, or prints each fault and exits 1.

set site https://beetlebug.org/ztk/
set root [file dirname [file dirname [file normalize [info script]]]]
set out [file normalize [lindex $argv 0]]
if {$out eq "" || ![file isdirectory $out]} {
    puts stderr "usage: site-check.tcl OUT"
    exit 2
}
cd $root

proc readFile {path} {
    set fh [open $path r]
    fconfigure $fh -encoding utf-8
    set text [read $fh]
    close $fh
    return $text
}

set bad {}

# The capabilities.
set main [readFile src/main.zig]
if {![regexp -line {^ *var allow_bits: u64 = (.*);$} $main -> line]} {
    lappend bad "src/main.zig: no line `var allow_bits: u64 = ...;`"
} else {
    set names [lsort [lmap {- n} [regexp -all -inline {Capability\.(\w+)} $line] { set n }]]
    set text [readFile SECURITY.md]
    if {![regexp -line {^\| Capability \| What it adds \| Default in `ztk` \|$} $text]} {
        lappend bad "SECURITY.md: no table with the header | Capability | What it adds | Default in `ztk` |"
    } else {
        set start [string first "| Capability | What it adds | Default in `ztk` |" $text]
        set rows {}
        foreach row [lrange [split [string range $text $start end] \n] 2 end] {
            if {![string match |* $row]} break
            if {[regexp {^\| `(\w+)` \|.*\| On \|$} $row -> n]} { lappend rows $n }
        }
        if {[lsort $rows] ne $names} {
            lappend bad "SECURITY.md: the capabilities that are on ([lsort $rows]) differ from allow_bits of src/main.zig ($names)"
        }
    }
}

# The pages of the site, from docs/site/fm/pages.fm: the Markdown file and
# its page path.
set pageOf {}
foreach line [split [readFile docs/site/fm/pages.fm] \n] {
    set line [string trim $line]
    if {$line eq "" || [string match #* $line] || [string match "group *" $line]} continue
    if {[catch {lassign $line src page}]} continue
    if {[string match *.md $src]} { dict set pageOf $src $page }
}

# A link to a URL of the site: a page with its anchor, or a file.
proc siteLink {from path frag} {
    global out site bad
    set path [lindex [split $path ?] 0]
    set target [file join $out $path]
    if {$path eq "" || [string match */ $path]} { set target [file join $target index.html] }
    if {![file isfile $target]} {
        lappend bad "$from: link to a missing page: $site$path"
    } elseif {[string match *.html $target] && [string first {http-equiv="refresh"} [set text [readFile $target]]] >= 0} {
        lappend bad "$from: link to a redirect: $site$path"
    } elseif {$frag ne "" && [string match *.html $target] && [string first "id=\"$frag\"" $text] < 0} {
        lappend bad "$from: link to a missing anchor: $site$path#$frag"
    }
}

# The links of each README.md outside docs/.
foreach src [split [string trim [exec git ls-files -- README.md */README.md]] \n] {
    if {$src eq "" || [string match docs/* $src]} continue
    set text [readFile $src]
    # Leave out code: fenced blocks and inline code.
    regsub -all -line {^```.*?^```} $text "" text
    regsub -all {`[^`\n]*`} $text "" text
    foreach {- href} [regexp -all -inline {\]\(([^)\s]+)(?:\s+"[^"]*")?\)} $text] {
        set frag ""
        regexp {^([^#]*)#(.*)$} $href -> href frag
        if {[string match $site* $href]} {
            siteLink $src [string range $href [string length $site] end] $frag
            continue
        }
        if {[regexp {^[a-z][a-z0-9+.-]*:} $href] || [string match //* $href] || $href eq ""} continue
        set parts {}
        foreach p [file split [file join [file dirname $src] $href]] {
            if {$p eq "."} continue
            if {$p eq ".." && [llength $parts]} { set parts [lrange $parts 0 end-1]; continue }
            lappend parts $p
        }
        set target [join $parts /]
        if {[dict exists $pageOf $target]} {
            lappend bad "$src: $href is a page of the site: link to $site[dict get $pageOf $target][expr {$frag ne "" ? "#$frag" : ""}]"
        }
    }
}

# The pages that moved: the old source file and the old URL.
set moved {
    docs/wasm-apps.md wasm-apps/
    docs/wasm/abi.md wasm/abi/
    docs/wasm/native.md wasm/native/
}
# The last part of each old URL, with the page
set old {}
foreach {file url} $moved {
    dict set old [file tail $url] [list $url [file normalize [file join $out $url]]]
    # git grep exits 1 when no line matches.
    if {[catch {exec git -C $root grep -n -I -e $file -e $site$url -- . :!changes :!CHANGELOG.md :!tools/site-check.tcl} hits]} { set hits "" }
    set hits [split [string trim $hits] \n]
    foreach h $hits { if {$h ne ""} { lappend bad "names the moved page $file: $h" } }
}
foreach f [glob -nocomplain -directory $out -type f *.html */*.html */*/*.html */*/*/*.html] {
    set text [readFile $f]
    if {[string first {http-equiv="refresh"} $text] >= 0} continue
    foreach {- href} [regexp -all -inline {href="([^"#]*)} $text] {
        # `file normalize` asks the disk, and a site has a million links. So only a
        # link that ends as an old URL does gets it, or one with no name at its end.
        set last [lindex [split [string trimright $href /] /] end]
        if {$last ni {"" . ..} && ![dict exists $old $last]} continue
        set abs [file normalize [file join [file dirname $f] $href]]
        foreach {- page} $old {
            lassign $page url at
            if {$abs eq $at} { lappend bad "[string range $f [string length $out]+1 end]: link to the old URL $url" }
        }
    }
}

# The pages for search engines.
set listed {}
if {[file isfile [file join $out sitemap.xml]]} {
    foreach {- u} [regexp -all -inline {<loc>([^<]+)</loc>} [readFile [file join $out sitemap.xml]]] { dict set listed $u 1 }
} else {
    lappend bad "no sitemap.xml"
}
proc pages {dir} {
    set found {}
    foreach f [glob -nocomplain -directory $dir *] {
        if {[file isdirectory $f]} {
            lappend found {*}[pages $f]
        } elseif {[file tail $f] eq "index.html"} {
            lappend found $f
        }
    }
    return $found
}
# The links of the sub-bar of ztk. In the file the links of one site
# come first: the sub-bar is aligned to the right, so the links of both
# sites keep their place on both sites.
set barLinks {}
set shared 0
foreach line [split [readFile docs/site/kit/links.tsv] \n] {
    if {$line eq "" || [string match #* $line]} continue
    lassign [split $line \t] name ztcl ztk
    if {($ztcl eq "-" || $ztk eq "-") && $shared} { lappend bad "docs/site/kit/links.tsv: the link $name of one site comes after a link of both sites" }
    if {$ztcl ne "-" && $ztk ne "-"} { set shared 1 }
    if {$ztk ne "-"} { lappend barLinks $name $ztk }
}
set count 0
foreach path [lsort [pages $out]] {
    set folder [string range [file dirname $path] [string length $out/] end]
    # The page of the playground: only its style sheets. The other files
    # of play/ are the web build.
    if {$folder eq "play" && [file tail $path] eq "index.html"} {
        set text [readFile $path]
        foreach {css re} {
            assets/kit/bb.css {<link rel="stylesheet" href="[^"]*assets/kit/bb\.css"}
            assets/ember.css {<link rel="stylesheet" href="[^"]*assets/ember\.css"}
        } {
            if {![regexp $re $text]} { lappend bad "${site}play/: no style sheet $css" }
        }
        continue
    }
    if {$folder eq "play" || [string match play/* $folder]} continue
    set url $site[expr {$folder eq "" ? "" : "$folder/"}]
    set text [readFile $path]
    if {[string first {http-equiv="refresh"} $text] >= 0} {
        if {[dict exists $listed $url]} { lappend bad "$url: a redirect in the sitemap" }
        continue
    }
    incr count
    if {![regexp {<link rel="stylesheet" href="[^"]*assets/kit/bb\.css"} $text]} { lappend bad "$url: no style sheet assets/kit/bb.css" }
    if {![regexp {<link rel="stylesheet" href="[^"]*assets/ember\.css"} $text]} { lappend bad "$url: no style sheet assets/ember.css" }
    if {[string first {<body class="app-body">} $text] >= 0} {
        # The page of a live app fills the window: it has no sub-bar,
        # only the bar with the link back.
    } elseif {[regexp {<nav class="bb-links"[^>]*?>(.*?)</nav>} $text - nav]} {
        set got {}
        foreach {- href name} [regexp -all -inline {<a href="([^"]*)"[^>]*>([^<]*)</a>} $nav] {
            regsub {^(\./|\.\./)*} $href {} href
            lappend got $name $href
        }
        if {$got ne $barLinks} { lappend bad "$url: the sub-bar has $got, and docs/site/kit/links.tsv has $barLinks" }
    } else {
        lappend bad "$url: no sub-bar"
    }
    if {![regexp {<title>[^<]+</title>} $text]} { lappend bad "$url: no title" }
    if {![regexp {<meta name="description" content="[^"]+"} $text]} { lappend bad "$url: no meta description" }
    set h1 [llength [regexp -all -inline {<h1[ >]} $text]]
    if {$h1 != 1} { lappend bad "$url: $h1 h1 elements" }
    if {![regexp {<link rel="canonical" href="([^"]+)"} $text -> canon] || [string map {&amp; &} $canon] ne $url} {
        lappend bad "$url: no canonical link to its URL"
    }
    if {![dict exists $listed $url]} { lappend bad "$url: not in sitemap.xml" }
    # Each tab group starts with its first tab. docs/site/tabs.js passes
    # over a group with no tab, as a pane of the search panel can be half
    # there, so only this check finds such a group on a built page.
    set groups [llength [regexp -all -inline {<div class="tabs(?: [^"]*)?">} $text]]
    set full [llength [regexp -all -inline {<div class="tabs(?: [^"]*)?">\s*<input type="radio"[^>]*? data-tab="} $text]]
    if {$groups != $full} { lappend bad "$url: [expr {$groups - $full}] tab groups with no tab" }
}

# The block "Set and get" of each option of each widget page.
set blocks 0
foreach cmd [lsort -unique [regexp -all -inline {"command": "[^"]+"} [readFile bindings/langs.json]]] {
    regexp {"command": "([^"]+)"} $cmd -> cmd
    set page reference/[string map {:: -} $cmd]
    if {[string match ztk::* $cmd] && ![file isfile [file join $out $page index.html]]} {
        set page commands/[string map {:: /} [string range $cmd 5 end]]
    }
    set f [file join $out $page index.html]
    if {![file isfile $f]} { lappend bad "$cmd: no page $page/"; continue }
    set text [readFile $f]
    set heads [regexp -all -inline -indices {<h3 id="-[^"]+">} $text]
    foreach m $heads {
        regexp {id="([^"]+)"} [string range $text {*}$m] -> o
        set from [expr {[lindex $m 1] + 1}]
        set end [expr {[regexp -indices -start $from {<h[23][ >]} $text e] ? [lindex $e 0] : [string length $text]}]
        set sec [string range $text $from $end]
        set at [string first {<p class="ref-sg">Set and get</p><div class="tabs ref-langs">} $sec]
        if {$at < 0} { lappend bad "$page/#$o: no block Set and get"; continue }
        set tabs [regexp -all -inline {data-tab="([^"]+)"} [string range $sec $at end]]
        # The tab C of the binding of ztk is "C (ztk)", and each block has
        # a tab "Tk C API" (ztk#2468).
        set names [lmap {- n} [lrange $tabs 0 11] { set n }]
        if {$names ne {Tcl {C (ztk)} Zig Go Rust {Tk C API}}} { lappend bad "$page/#$o: the block has the tabs $names"; continue }
        incr blocks
    }
}

# The page Download names the release of the docs build: the version of
# docs/download.md is ZTK_VERSION of docs/release.txt, which the Docs
# workflow reads, so its links go to the files of the release that the
# site shows.
set dl [readFile docs/download.md]
set rel [readFile docs/release.txt]
if {![regexp {The current release is \*\*([^*]+)\*\*} $dl - dlv]} {
    lappend bad "docs/download.md: no line \"The current release is **VERSION**\""
} elseif {![regexp -line {^ZTK_VERSION=(\S+)$} $rel - wfv]} {
    lappend bad "docs/release.txt: no line ZTK_VERSION=VERSION"
} elseif {$dlv ne $wfv || [regsub -all {\d+\.\d+\.\d+-[a-z]+\.\d+} $dl $wfv] ne $dl} {
    lappend bad "docs/download.md: each version must be $wfv, the ZTK_VERSION of docs/release.txt"
}

if {[llength $bad]} {
    puts stderr "site-check: [llength $bad] faults:\n[join $bad \n]"
    exit 1
}
puts "site-check: the capabilities of SECURITY.md, the links of each README.md, $count pages with their sub-bar, and $blocks blocks Set and get"
exit
