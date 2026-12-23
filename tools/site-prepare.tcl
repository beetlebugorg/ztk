# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Writes the files that the plugin of the ztk site of Flight Manual
# (sites/ztk/ztk.tcl of beetlebugorg/flight-manual) reads, into OUT. These
# steps run ztk with exec and draw windows, so they stay out of Flight
# Manual: the plugin only reads their files.
#
#   ztk --headless --allow interp,exec,file,channels,event,package,clock,env tools/site-prepare.tcl OUT
#
# OUT is zig-out/fm by default. It gets:
#
# - api.json: the API index for agents (tools/api-index.tcl), from this
#   build, so that it is never stale;
# - pages.json: the pages of the widget reference (tools/refdoc.tcl pages);
# - changes.tsv: the time of each entry of changes/ (git log);
# - looks.txt and looks/: the list and the pictures of the widget
#   reference, light and dark, at a scale of 2 (tools/ref-looks.tcl);
# - samples/: the sample of each widget in each look of ztk, light and
#   dark (tools/samples.tcl), with the check that each widget has one,
#   and boxes.txt, the box of the widgets in each sample;
# - sheets/ and sheets.txt: the contact sheets (tools/sheets.tcl), light
#   and dark, and their cells. The cursor names come from the map of
#   src/platform/platform.zig. Two cells or two pictures of the reference
#   with the same pixels need a note that says why, or the tool fails;
# - shots/: the pictures of the docs that the build makes
#   (tools/pictures.py, docs/dev/pictures.md), next to the stored ones of
#   docs/site/shots/, and the pictures of each theme for docs/themes.md;
# - why/ and why.tsv: the pictures and the values of the page "Why
#   ztk?", from docs/why/measure.tcl and the start time measured here;
# - play/, play.html, and apps/: the web build of zig-out/web, its page,
#   and the apps of the site in one WebAssembly file each, when
#   zig-out/web has ztk.wasm;
# - ztk-search.tcl: docs/site/search-ext.tcl with the lists of
#   the widgets with a small picture and of the commands with samples,
#   and docs/site/langopt.tcl, the code of the options in each language;
# - guide/: the Ember guide as HTML, its PDFs, and its tokens
#   (tools/guide/run.tcl), for the page design/;
# - sizes.txt: the width and the height of each PNG file of
#   docs/site/shots/, shots/, looks/, samples/, sheets/, and why/, a line "PATH W H",
#   with PATH from the top of the checkout.
#
# It prints one line for each step, at its end, with the seconds that the
# step took, so the log of a run shows where its time goes.

set root [file dirname [file dirname [file normalize [info script]]]]
set out [file normalize [expr {[llength $argv] ? [lindex $argv 0] : [file join $root zig-out fm]}]]
set ztk [info nameofexecutable]
cd $root

# The line of a step, with its seconds since the line before.
set stepStart [clock milliseconds]
proc say {text} {
    set now [clock milliseconds]
    puts "site-prepare: $text ([format %.1f [expr {($now - $::stepStart) / 1000.0}]] s)"
    set ::stepStart $now
}

proc fail {message} {
    # stdout first: in a log the message comes after the lines before it.
    flush stdout
    puts stderr "site-prepare: $message"
    exit 1
}

# The commands that an app in a folder of its own needs, as PROJECTS of
# tools/pictures.py. The build of the site uses the ztk of the last
# release: an app that needs a newer command has no picture and no
# bundle until a release has it.
set needs {vector {ztk::shortcut ztk::document}}
proc missing {app} {
    set out {}
    foreach n [expr {[dict exists $::needs $app] ? [dict get $::needs $app] : {}}] {
        if {[info commands $n] eq ""} { lappend out $n }
    }
    return $out
}

# Runs ztk with ARGS and gives its output. An error ends the tool.
proc ztk {args} {
    global ztk
    if {[catch {exec $ztk --headless {*}$args 2>@1} text]} {
        fail "ztk [lrange $args end-3 end] failed:\n$text"
    }
    return $text
}

proc readFile {path} {
    set fh [open $path r]
    fconfigure $fh -encoding utf-8
    set text [read $fh]
    close $fh
    return $text
}

file delete -force $out
file mkdir $out

# The pages and the pictures of the widget reference.
ztk --allow interp,exec tools/refdoc.tcl pages [file join $out pages.json]
ztk --allow interp,exec tools/refdoc.tcl looks [file join $out looks.txt]
foreach scheme {light dark} {
    ztk --scale 2 {*}[expr {$scheme eq "dark" ? "--dark" : ""}] --allow file,channels,event \
        tools/ref-looks.tcl [file join $out looks.txt] [file join $out looks] $scheme
}
say "pages.json, looks/"

# changes.tsv: the name of each entry of changes/, the time (ISO-8601
# UTC) of the commit that added it, or now when git has none. The site
# groups the unreleased entries by it (docs/site/fm/ztk.tcl, z::changelog).
set rows {}
foreach f [lsort [glob -nocomplain -tails -directory changes *.md]] {
    if {$f eq "README.md"} { continue }
    set sec ""
    catch { set sec [string trim [exec git log --diff-filter=A --format=%ct -1 -- changes/$f]] }
    if {![string is integer -strict $sec]} { set sec [clock seconds] }
    # The third column is the text to show: the plugin has no clock.
    set show "[clock format $sec -format %b -gmt 1] [string trimleft [clock format $sec -format %d -gmt 1] 0], [clock format $sec -format %H:%M -gmt 1] UTC"
    lappend rows "$f\t[clock format $sec -format %Y-%m-%dT%H:%M:%SZ -gmt 1]\t$show"
}
set fh [open [file join $out changes.tsv] w]
puts $fh [join $rows \n]
close $fh

# The samples, in each look.
say [ztk --allow exec,file,channels,event,interp tools/samples.tcl [file join $out samples]]
file rename -force [file join $out samples boxes.txt] [file join $out boxes.txt]

# The contact sheets. The cursor shapes are the names of the enum Cursor
# of src/platform/platform.zig, and the names of Tk are the pairs of its
# fromTk.
set src [readFile src/platform/platform.zig]
set start [string first "pub const Cursor = enum \{" $src]
set end [string first "pub fn" $src $start]
set shapes [regexp -all -inline -line {^\s+([a-z_]+),\s*$} [string range $src $start $end]]
set tk [string first "pub fn fromTk" $src $start]
set names [regexp -all -inline {\.\{ "([^"]+)", \.([a-z_]+) \}} [string range $src $tk [string first "return null" $src $tk]]]
if {![llength $shapes] || ![llength $names]} { fail "no cursor shapes or names in src/platform/platform.zig" }
set cursors [file join $out cursors.txt]
set fh [open $cursors w]
foreach {- x} $shapes { puts $fh "* $x" }
foreach {- n x} $names { puts $fh "$n $x" }
close $fh
foreach scheme {light dark} {
    ztk --scale 2 {*}[expr {$scheme eq "dark" ? "--dark" : ""}] --allow file,channels \
        tools/sheets.tcl $cursors [file join $out sheets] $scheme
}
file delete $cursors
file rename -force [file join $out sheets cells.txt] [file join $out sheets.txt]
say "sheets/"

# The bytes of a picture.
proc bytes {path} {
    set fh [open $path rb]
    set data [read $fh]
    close $fh
    return $data
}

# The checks of the pictures with the same pixels (ztk#821, ztk#828):
# two cells of one group of a contact sheet, or two values of one row of
# pictures of the reference, with the same bytes in light and in dark,
# need a note that says why: a `<!-- same: A B: TEXT -->` line of the
# page of the sheet, or the `-note` of the `look`.
set bad {}
set seen {}
foreach line [split [string trim [readFile [file join $out sheets.txt]]] \n] {
    lassign [split $line \t] sheet cell group
    set key [list $sheet $group [bytes [file join $out sheets $sheet $cell-light.png]] [bytes [file join $out sheets $sheet $cell-dark.png]]]
    if {[dict exists $seen $key]} {
        set other [dict get $seen $key]
        set notes [regexp -all -inline -line {^<!-- same: ([a-z0-9_-]+) ([a-z0-9_-]+): } [readFile docs/sheets/$sheet.md]]
        set ok 0
        foreach {- a b} $notes { if {[lsort [list $a $b]] eq [lsort [list $other $cell]]} { set ok 1 } }
        if {!$ok} { lappend bad "sheet $sheet: $other and $cell" }
    } else {
        dict set seen $key $cell
    }
}
package require ztcl::json
foreach p [ztcl::json parse [readFile [file join $out pages.json]]] {
    foreach {- fig} [regexp -all -inline {<figure class="ref-look">(.*?)</figure>} [dict get $p body]] {
        set note ""
        if {[regexp {<figcaption>(.*?)</figcaption>} $fig -> cap]} {
            set note [string trim [regsub {^Each with <code>.*?</code>\.\s*} $cap ""]]
        }
        set seen {}
        foreach {- name label} [regexp -all -inline {<img src="refdoc-look:([^"]*)-light\.png".*?</picture><code>([^<]*)</code>} $fig] {
            set key [list [bytes [file join $out looks $name-light.png]] [bytes [file join $out looks $name-dark.png]]]
            dict lappend seen $key $label
        }
        dict for {key labels} $seen {
            if {[llength $labels] > 1 && $note eq ""} { lappend bad "[dict get $p page]: [join $labels {, }]" }
        }
    }
}
if {[llength $bad]} {
    fail "pictures with the same pixels and no note that says why:\n[join $bad \n]"
}
say "no picture with the same pixels as another and no note"

# The pictures that the build makes, with the cache of tools/pictures.py.
set python [expr {[auto_execok python3] ne "" ? "python3" : "python"}]
if {[catch {exec $python -I tools/pictures.py [file join $out shots] 2>@1} text]} { fail "tools/pictures.py failed:\n$text" }
say "shots/, [lindex [split [string trim $text] \n] end]"
# The pictures of the row "On the desktop": each app in the window frame
# of the theme, made by the ztk of the build (tools/desk-shots.tcl).
if {[catch {exec $ztk --headless --allow exec,file,channels,env tools/desk-shots.tcl [file join $out shots] $ztk 2>@1} text]} {
    fail "tools/desk-shots.tcl failed:\n$text"
}
say "shots/, the pictures of the desktop apps"
# The pictures of the page Themes (docs/themes.md): the window of
# examples/theme-gallery.tcl in each theme of ztk::style themes, light and
# dark, at a scale of 2, as theme-NAME-SCHEME.png.
foreach theme [ztk::style themes] {
    foreach scheme {light dark} {
        set png [file join $out shots theme-$theme-$scheme.png]
        if {[catch {exec $ztk --headless {*}[expr {$scheme eq "dark" ? "--dark" : ""}] --scale 2 --theme $theme \
                --exit-after-frames 2 --screenshot $png examples/theme-gallery.tcl 2>@1} text] || ![file isfile $png]} {
            fail "the picture of the theme $theme ($scheme) failed:\n$text"
        }
    }
}
say "shots/, the pictures of [llength [ztk::style themes]] themes"
# The still pictures of the apps of the site that run from a bundle
# (build-docs.py APPS): NAME-live-SCHEME.png.
foreach {name still} [list observe examples/observe-mock/shots/observe-overview-live vector [file join $out shots vector]] {
    if {[set m [missing $name]] ne ""} {
        say "no still of $name: this ztk has no [join $m {, }]"
        continue
    }
    foreach scheme {light dark} {
        file copy -force $still-$scheme.png [file join $out shots $name-live-$scheme.png]
    }
}

# The values and the pictures of the page "Why ztk?" (build-docs.py
# why_values): docs/why/measure.tcl writes why/values.tsv and the
# pictures, then the build of the program, the start time (the median of
# 7 runs that start, draw docs/why/form.tcl, write its picture, and end),
# and whether the 7 pictures are the same. A release build in
# zig-out/release is used when it exists; the page names the build.
package require ztcl::crypto
set why [file join $out why]
file mkdir $why
set exe $ztk
foreach name {ztk ztk.exe} {
    if {[file isfile zig-out/release/bin/$name]} { set exe [file normalize zig-out/release/bin/$name] }
}
if {[catch {exec $exe --headless --scale 2 --allow file,channels docs/why/measure.tcl $why 2>@1} text]} {
    fail "docs/why/measure.tcl failed:\n$text"
}
set version [split [exec $exe --version]]
set mode [string map {fast ReleaseFast safe ReleaseSafe small ReleaseSmall debug Debug} [lindex $version end]]
set times {}
set sums {}
for {set k 0} {$k < 7} {incr k} {
    set shot [file join $why start$k.png]
    set t0 [clock microseconds]
    catch {exec $exe --headless --scale 2 --exit-after-frames 1 --screenshot $shot docs/why/form.tcl 2>@1}
    lappend times [expr {[clock microseconds] - $t0}]
    lappend sums [expr {[file isfile $shot] ? [binary encode hex [ztcl::crypto::hash sha256 [bytes $shot]]] : ""}]
    file delete $shot
}
set fh [open [file join $why values.tsv] a]
puts $fh "build\t$mode, [lindex $version 3]"
puts $fh "start_ms\t[expr {round([lindex [lsort -integer $times] 3] / 1000.0)}]"
puts $fh "same_pixels\t[expr {[lindex $sums 0] ne "" && [llength [lsort -unique $sums]] == 1 ? "yes" : "no"}]"
puts $fh "runs\t7"
puts $fh "sha\t[string range [lindex $sums 0] 0 15]"
close $fh
file rename -force [file join $why values.tsv] [file join $out why.tsv]
say "why/, why.tsv"

# The web build (zig build wasm) as play/, and each app of the site that
# runs from a bundle as apps/NAME/ (build-docs.py APPS and bundle_apps):
# `ztk bundle --target wasm` with the ztk.wasm of the web build, and the
# style sheet of the app as app.css. The app uses the fonts of play/, so
# the folder of fonts of the bundle goes away. With no web build, play/
# and apps/ are empty, as a build of build-docs.py with no --live.
file mkdir [file join $out play] [file join $out apps]
if {[file isfile zig-out/web/ztk.wasm]} {
    foreach f [glob -directory zig-out/web *] { file copy -force $f [file join $out play] }
    # The plugin writes the page of play/ with the top bar of the site.
    file rename -force [file join $out play index.html] [file join $out play.html]
    # An empty list of files bundles the project of ztcl.project, with
    # its grants: the vector tool keeps its files in the browser.
    foreach {name dir files css} {
        observe examples/observe-mock {main.tcl data.tcl charts.tcl app.css} app.css
        vector examples/vector {} vector.css
    } {
        if {[set m [missing $name]] ne ""} {
            say "no app $name: this ztk has no [join $m {, }]"
            continue
        }
        set dest [file normalize [file join $out apps $name]]
        file mkdir $dest
        set here [pwd]
        cd $dir
        set failed [catch {exec $ztk bundle --target wasm --runner [file join $root zig-out web ztk.wasm] -o [file join $dest $name.wasm] {*}$files 2>@1} text]
        cd $here
        if {$failed} { fail "ztk bundle of the app $name: $text" }
        file delete -force [file join $dest fonts]
        file copy -force [file join $dir $css] [file join $dest app.css]
    }
    say "play/, apps/"
} else {
    say "no zig-out/web/ztk.wasm (zig build wasm): play/ and apps/ stay empty"
}

# The API index for agents: each command, and each widget command with
# its options and their defaults, from this build.
if {[catch {exec $ztk --headless --exit-after-frames 1 [file join $root tools api-index.tcl] 2>@1} json]} {
    fail "tools/api-index.tcl failed:\n$json"
}
set fh [open [file join $out api.json] w]
puts $fh $json
close $fh
say "api.json"

# The Ember guide (tools/guide/run.tcl): the guide as HTML, its letter
# and poster PDFs, and the tokens, for the page design/ of the site. The
# guide needs a ztcl program (ZTCL, or ztcl on the PATH) and a Chromium
# (CHROME, or chromium or google-chrome on the PATH). With no ztcl
# program it keeps the guide of an earlier run, and with none it fails.
# SITE_GUIDE=kept takes the guide of tools/guide/out as it is, with no
# run: the Docs run sets it when the guide comes from its cache.
set guide [file join $out guide]
# The first program of NAMES in the folders of PATH, or "". (auto_execok
# of ztk does not read PATH.) It needs the capability env.
proc onPath {names} {
    if {![info exists ::env(PATH)]} { return "" }
    foreach name $names {
        foreach dir [split $::env(PATH) :] {
            set f [file join $dir $name]
            if {$dir ne "" && [file isfile $f] && [file executable $f]} { return $f }
        }
    }
    return ""
}
set ztclProg [expr {[info exists ::env(ZTCL)] ? $::env(ZTCL) : [onPath ztcl]}]
set chromeProg [expr {[info exists ::env(CHROME)] ? $::env(CHROME) : [onPath {chromium google-chrome}]}]
set guideFrom ""
if {[info exists ::env(SITE_GUIDE)] && $::env(SITE_GUIDE) eq "kept" && [file isfile tools/guide/out/guide-letter.html]} {
    set guideFrom ", from the cache"
} elseif {$ztclProg ne "" && $chromeProg ne ""} {
    # An old ztcl program gives no path for info nameofexecutable: the
    # guide reads the program from ZTCL then.
    set ::env(ZTCL) $ztclProg
    # The output goes to a log, so that a failure shows its last lines
    # and the error code, also when the message of exec is empty.
    file mkdir $out
    set log [file join $out guide.log]
    if {[catch {exec $ztclProg --allow file,channels,exec,clock,package,env --tclsh tools/guide/run.tcl $ztk $chromeProg >& $log} text opts]} {
        set tail ""
        catch {
            set fh [open $log]
            set tail [string range [read $fh] end-4000 end]
            close $fh
        }
        fail "tools/guide/run.tcl failed ([dict get $opts -errorcode]): $text\n$tail"
    }
} elseif {![file isfile tools/guide/out/guide-letter.html]} {
    # The check of a land (tools/land.tcl) sets SITE_GUIDE=optional: a
    # host with no ztcl or Chromium builds the site with no guide there.
    # The docs build has no such setting, so the guide is never missing
    # from the published site.
    if {[info exists ::env(SITE_GUIDE)] && $::env(SITE_GUIDE) eq "optional"} {
        # Empty files at the paths of the guide keep the links of the
        # pages whole. The land check deletes the site after its checks.
        say "no Ember guide: no ztcl program (ZTCL) or no Chromium (CHROME); empty files in guide/"
        file delete -force $guide
        file mkdir [file join $guide fonts] [file join $guide shots]
        foreach f {guide-letter.html guide-poster.html ember-guide-letter.pdf ember-guide-poster.pdf ember.tokens.json ember.light.tokens.json ember.dark.tokens.json ember.sets.tokens.json ember.spec.json hero-light.png hero-dark.png} {
            close [open [file join $guide $f] w]
        }
        set noGuide 1
    } else {
        fail "the Ember guide needs a ztcl program (ZTCL) and a Chromium (CHROME)"
    }
}
if {![info exists noGuide]} {
    file delete -force $guide
    file mkdir $guide
    foreach f {guide-letter.html guide-poster.html ember-guide-letter.pdf ember-guide-poster.pdf ember.tokens.json ember.light.tokens.json ember.dark.tokens.json ember.sets.tokens.json ember.spec.json hero-light.png hero-dark.png fonts shots} {
        file copy [file join tools guide out $f] $guide
    }
    say "the Ember guide in guide/$guideFrom"
}

# The extension of the search panel (docs/site/search-ext.tcl) with its
# lists in front: the widgets with a picture with their default options
# of 10 KB or less in light and in dark (the pane loads only small
# pictures), and the commands with samples.
set widgets {}
foreach d [lsort [glob -nocomplain -types d -directory [file join $out looks] *]] {
    set ok 1
    foreach s {light dark} {
        set f [file join $d default-$s.png]
        if {![file isfile $f] || [file size $f] > 10240} { set ok 0 }
    }
    if {$ok} { lappend widgets [file tail $d] }
}
set samples [lmap d [lsort [glob -nocomplain -types d -directory [file join $out samples] *]] { file tail $d }]
set fh [open [file join $out ztk-search.tcl] w]
fconfigure $fh -encoding utf-8
puts $fh "namespace eval ztk::search { variable widgets {$widgets}; variable samples {$samples} }"
# The slug and the make of each picture WIDGET/default, from
# tools/ref-looks.tcl, and docs/site/ref-widget.tcl, which makes them:
# with them the panel draws the widgets live in ztk.wasm.
set make {}
set df [file join $out defaults.txt]
if {[file isfile $df]} {
    foreach line [split [readFile $df] \n] {
        if {[string trim $line] ne ""} { lappend make {*}$line }
    }
}
puts $fh [list namespace eval ztk::search [list variable make $make]]
puts -nonewline $fh [readFile docs/site/ref-widget.tcl]
puts -nonewline $fh [readFile docs/site/langopt.tcl]
puts -nonewline $fh [readFile docs/site/search-ext.tcl]
close $fh
say "ztk-search.tcl, [llength $widgets] widgets, [llength $samples] samples, [expr {[llength $make] / 2}] live"

# The size of a PNG file, from its IHDR chunk.
proc pngSize {path} {
    set fh [open $path rb]
    set head [read $fh 24]
    close $fh
    binary scan $head @16IuIu w h
    return [list $w $h]
}

# The PNG files of a folder and its folders, sorted.
proc pngs {dir} {
    set out {}
    foreach f [lsort [glob -nocomplain -directory $dir *]] {
        if {[file isdirectory $f]} {
            lappend out {*}[pngs $f]
        } elseif {[string match *.png $f]} {
            lappend out $f
        }
    }
    return $out
}

set lines {}
set rel [string length $root/]
foreach f [concat [lsort [glob -nocomplain docs/site/shots/*.png]] [pngs [file join $out shots]] \
        [pngs [file join $out looks]] [pngs [file join $out samples]] [pngs [file join $out sheets]] [pngs $why]] {
    set path [file normalize $f]
    lappend lines "[string range $path $rel end] [join [pngSize $path]]"
}
set fh [open [file join $out sizes.txt] w]
puts -nonewline $fh [join $lines \n]\n
close $fh
say "sizes.txt, [llength $lines] pictures"
exit
