# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Checks the command reference of docs/commands/ against the source.
#
# 1. Each command that src/ registers (`it.register("ztk::...")`, a
#    `proc ::ztk::NAME` of src/library/, and a class or proc of
#    src/native/ios/, also with the namespace ztk::android) has a line in
#    docs/site/fm/pages.fm, and each line has a page. `internal` lists
#    the commands with no page. `aliases` maps a second name of a command
#    to the name of its page.
# 2. Each page has these headings in this order: the name of the command
#    as the h1, then Synopsis, Arguments, Return value, Errors, Platforms,
#    Example, and See also.
# 3. docs/commands/README.md links to each page.
# 4. The section Synopsis is one `tcl` block, with each placeholder in
#    capitals and each optional part in `?...?`: no `<name>` and no
#    `[-option]`. The first table of the section Arguments has the
#    columns Name, Type, Default, and Description (WRITING.md, "Commands
#    in the docs").
# 5. With a ztk program, the block of the section Example of each page
#    runs in `ztk --headless` with no error, in a new folder, or in
#    tests/wasm for the pages of ztk::wasm::, which run hello.wasm. A
#    `text` block after the code is its output, and the run must print
#    it (ztk#2363). The
#    pages of ztk::ios and ztk::android are skipped: each namespace
#    exists only in an app on its phone.
#
#   ztk --headless --allow file,channels,exec tools/check-commands.tcl ?ZTK?

set root [file dirname [file dirname [file normalize [info script]]]]
set ztk [expr {[llength $argv] ? [file normalize [lindex $argv 0]] : ""}]
# On Windows the program is ztk.exe: the lander names it with no .exe.
if {$ztk ne "" && ![file exists $ztk] && [file exists $ztk.exe]} { set ztk $ztk.exe }

proc slurp {path} {
    set f [open $path r]
    fconfigure $f -encoding utf-8 -translation lf
    set text [read $f]
    close $f
    return $text
}

set headings {Synopsis Arguments {Return value} Errors Platforms Example {See also}}
# Commands with no page of their own: the helpers of ztk itself, and the
# classes of ztk::ios that a script gets from another command. The page
# of ztk::ios has the methods of Object, Container, and Navigable, the
# page of ztk::ios::alert has Alert, the page of ztk::ios::photos has
# PhotoPicker, and the page of ListScreen has Cell.
set internal {ztk::ios::_view ztk::wasm::utf8 ztk::ios::Object ztk::ios::Container
    ztk::ios::Navigable ztk::ios::Alert ztk::ios::PhotoPicker ztk::ios::Cell ztk::ios::TextInput}
# The steps of ztk::wasm::run in src/library/wasm/host.tcl.
foreach n {Add App boot Call Claim Drop In NoWindow Window bytes color command device_event device_grant enum event f64s fail put_bytes put_f64s put_str put_words start str words} {
    lappend internal ztk::wasm::$n
}
# The classes that the Android backend lacks: they give `bad kind`, and
# the page of ztk::android says so.
lappend internal ztk::android::TabScreen ztk::android::TextView ztk::android::TextInput \
    ztk::android::TkScreen ztk::android::DatePicker ztk::android::photos \
    ztk::android::Slider
# The commands with a page in the reference of docs/reference/, not in
# docs/commands/.
lappend internal ztk::canvas
# The second names of a command: the page of the first name covers each.
set aliases {ztk::flex flex}
# The commands whose page is an entry of docs/reference (the widget
# reference), not a page of docs/commands.
lappend internal ztk::badge ztk::toast ztk::webview ztk::chart
# ztk::wasm::wit:: reads the WIT text of `ztk::wasm::run -interface`.
set internalNs {ztk::priv:: ztk::dialog:: ztk::claude:: ztk::wasm::glue:: ztk::wasm::tk:: ztk::wasm::native:: ztk::wasm::wit::}

# The files below DIR whose names match PATTERN.
proc files {dir pattern} {
    set out [glob -nocomplain -types f -directory $dir $pattern]
    foreach sub [glob -nocomplain -types d -directory $dir *] {
        lappend out {*}[files $sub $pattern]
    }
    return $out
}

proc registered {} {
    global root internal aliases internalNs
    set names {}
    foreach f [files [file join $root src] *.zig] {
        foreach {- n} [regexp -all -inline {\mregister\("((?:ztk|tkdnd)::[A-Za-z0-9_:]+)"} [slurp $f]] { dict set names $n 1 }
    }
    foreach f [files [file join $root src library] *.tcl] {
        foreach {- n} [regexp -all -line -inline {^proc (?:::)?(ztk::[A-Za-z0-9_:]+)} [slurp $f]] { dict set names $n 1 }
    }
    foreach f [glob -nocomplain -directory [file join $root src native ios] *.tcl] {
        foreach {- n} [regexp -all -line -inline {^(?:oo::class create|proc) (?:::)?(ztk::ios::[A-Za-z][A-Za-z0-9_]*)} [slurp $f]] { dict set names $n 1 }
    }
    # Android loads the same scripts with ztk::android in place of ztk::ios
    # (src/native/command.zig).
    foreach n [dict keys $names] {
        if {[string match ztk::ios* $n]} { dict set names [string map {ztk::ios ztk::android} $n] 1 }
    }
    set skip $internal
    foreach n $internal {
        if {[string match ztk::ios* $n]} { lappend skip [string map {ztk::ios ztk::android} $n] }
    }
    set out {}
    foreach n [dict keys $names] {
        if {$n in $skip || [string first ::_ $n] >= 0} { continue }
        set ns 0
        foreach p $internalNs { if {[string match $p* $n]} { set ns 1 } }
        if {$ns} { continue }
        if {[dict exists $aliases $n]} { set n [dict get $aliases $n] }
        dict set out $n 1
    }
    return [dict keys $out]
}

# The command pages of docs/site/fm/pages.fm: a dict of the name and the
# source file. A line is the file, the page, and the title, which is the
# name of the command.
proc listed {} {
    global root
    set out {}
    foreach line [split [slurp [file join $root docs site fm pages.fm]] \n] {
        if {![regexp {^(docs/commands/\S+\.md)\s+\S+\s+(.+)$} $line -> src title]} { continue }
        if {$src eq "docs/commands/README.md"} { continue }
        set title [string trim $title]
        if {[string index $title 0] in {\" \{}} { set title [lindex $title 0] }
        dict set out $title $src
    }
    return $out
}

# TEXT with no fenced code: a line that starts with ``` opens a block,
# and the next such line closes it.
proc prose {text} {
    set out {}
    set in 0
    foreach line [split $text \n] {
        if {[string match ```* $line]} { set in [expr {!$in}]; continue }
        if {!$in} { lappend out $line }
    }
    join $out \n
}

# The text of the section "## NAME" of TEXT, up to the next "## " line
# out of a code block; "" with no such section.
proc section {text name} {
    set out {}
    set state 0
    set in 0
    foreach line [split $text \n] {
        if {[string match ```* $line]} { set in [expr {!$in}] }
        if {!$in && [string match "## *" $line]} {
            if {$state == 1} { break }
            if {$line eq "## $name"} { set state 1; continue }
        }
        if {$state == 1} { lappend out $line }
    }
    join $out \n
}

set bad {}
set listed [listed]
foreach n [lsort [registered]] {
    if {![dict exists $listed $n]} { lappend bad "$n: no line in docs/site/fm/pages.fm, and no page" }
}
set index [slurp [file join $root docs commands README.md]]
set examples {}
dict for {n src} $listed {
    set path [file join $root $src]
    if {![file isfile $path]} {
        lappend bad "$n: no page $src"
        continue
    }
    set text [slurp $path]
    set prose [prose $text]
    set h1 {}
    foreach {- h} [regexp -all -line -inline {^# (.*)$} $prose] { lappend h1 $h }
    if {$h1 ne [list "`$n`"]} { lappend bad "$src: the h1 must be `$n` in backticks" }
    set found {}
    foreach {- h} [regexp -all -line -inline {^## (.*)$} $prose] { lappend found $h }
    if {$found ne $headings} { lappend bad "$src: the headings are {[join $found {, }]}, and must be {[join $headings {, }]}" }
    set syn [string trim [section $text Synopsis]]
    if {$syn ne ""} {
        if {![string match "```tcl\n*\n```" $syn]} {
            lappend bad "$src: the section Synopsis must be one tcl block"
        } elseif {[regexp {<[a-z][\w-]*>|\[-} $syn]} {
            lappend bad "$src: a synopsis has a placeholder in <> or an option in \[\]: use capitals and ?-option VALUE?"
        }
    }
    set args [section $prose Arguments]
    if {$args ne ""} {
        # The first table of the section; a later table, such as one of
        # events, has its own columns.
        if {[regexp {(?n)^(\|.*\|)\n\|[-:| ]+\|$} $args -> head]} {
            set cols {}
            foreach c [split [string trim $head |] |] { lappend cols [string trim $c] }
            if {$cols ne {Name Type Default Description}} {
                lappend bad "$src: the table of Arguments must have the columns Name, Type, Default, and Description"
            }
        }
    }
    set link [string range $src [string length docs/commands/] end]
    if {[string first "]($link)" $index] < 0} { lappend bad "docs/commands/README.md: no link to $link" }
    # A live marker such as `<!-- live; resize: ... -->` can come before the block.
    set ex [string trimleft [section $text Example]]
    regsub {^<!-- [^\n]* -->\n+} $ex "" ex
    set code ""
    set want ""
    if {[string match "```tcl\n*" $ex]} {
        set end [string first "\n```" $ex 6]
        if {$end >= 0} { set code [string range $ex 7 $end] }
        # A text block after the code is its output, which the run must
        # print (ztk#2363).
        set rest [string trimleft [string range $ex [expr {$end + 4}] end]]
        if {[string match "```text\n*" $rest]} {
            set e2 [string first "\n```" $rest 7]
            if {$e2 >= 0} { set want [string range $rest 8 $e2-1] }
        }
    }
    if {$code eq ""} {
        lappend bad "$src: the section Example has no tcl block"
    } elseif {![string match ztk::ios* $n] && ![string match ztk::android* $n]} {
        lappend examples $src [list $code $want]
    }
}
if {$ztk ne ""} {
    set work [file join $root zig-out check-commands]
    file delete -force $work
    file mkdir $work
    set file [file join $work example.tcl]
    foreach {src ex} $examples {
        lassign $ex code want
        # LF on each system: a CR after a backslash at the end of a line
        # would end the line on Windows.
        set f [open $file w]
        fconfigure $f -encoding utf-8 -translation lf
        puts -nonewline $f "$code\nupdate\nexit 0\n"
        close $f
        # The examples of ztk::wasm:: run the module tests/wasm/hello.wasm.
        set dir [expr {[string match docs/commands/wasm/* $src] ? [file join $root tests wasm] : $work}]
        set here [pwd]
        cd $dir
        # A command with a grant of ztk runs with that grant.
        set grant {}
        set failed [catch {exec $ztk --headless {*}$grant $file 2>@1} out]
        cd $here
        if {$failed} {
            lappend bad "$src: the example fails: [string range [string trim $out] end-299 end]"
        } elseif {$want ne "" && [string trim $out] ne [string trim $want]} {
            lappend bad "$src: the example prints \"[string trim $out]\", and the page shows \"[string trim $want]\""
        }
    }
    file delete -force $work
}
if {[llength $bad]} {
    puts stderr "the command reference:\n[join $bad \n]"
    exit 1
}
puts "checked [dict size $listed] command pages[expr {$ztk ne "" ? " and ran [expr {[llength $examples] / 2}] examples" : ""}]"
exit 0
