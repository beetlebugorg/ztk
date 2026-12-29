# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Builds the docs site with Flight Manual (beetlebugorg/flight-manual). The
# site file, the list of pages, the page template, and the plugin of the
# site are in docs/site/fm/. Flight Manual is only the tool, at a pinned
# commit. The tool:
#
# 1. gets Flight Manual at the commit of `pin` below into
#    zig-out/fm-tool, or uses the checkout of -fm DIR.
# 2. writes the files that tools make and that are not in git:
#    bindings/langs.json (`zig build bindings`) and docs/cli.md
#    (tools/cli-doc.sh), and the files that the plugin reads into
#    zig-out/fm with tools/site-prepare.tcl, unless -keep is given and
#    they exist;
# 3. builds the site into OUT with the `ztk` program that runs this tool,
#    or the program of -runner FILE. -fm-runner FILE gives another
#    program for this step only, such as a `ztcl` program: Flight Manual
#    needs no Tk. A name with no "/" is a program on the PATH. CI uses the
#    ztcl of the action setup-ztcl of Flight Manual at the pin, because
#    the ztk program keeps the memory of a script until its end
#    (ztk#1462).
# 4. writes a WebP beside each PNG of OUT and adds it to the <picture>
#    of each page, with tools/site-webp.tcl and the ztk program of step 3
#    (ztk#1448).
#
#   zig-out/bin/ztk --headless --allow interp,exec,file,channels,event,package,clock \
#       tools/site.tcl ?-fm DIR? ?-runner FILE? ?-fm-runner FILE? ?-keep? OUT
#
# With SITE_CACHE=DIR in the environment, the two slow steps keep what
# they made in DIR for the next build, such as the next check of a land:
# the model of the search by meaning in DIR/fm, which the build copies
# into .fm-cache of the root and back, and the WebP files in DIR/webp
# (tools/site-webp.tcl). Flight Manual trains the model again when its
# inputs changed by more than a tenth.
#
# The model of the search by meaning trains in the runner, so a release
# build is faster. For the live examples, the games, and play/, build the
# web build first: `zig build wasm`.

# The commit of Flight Manual that builds the site. A site that needs a
# newer Flight Manual goes in with a change of this pin, and of the ref of
# setup-ztcl in .github/workflows/docs.yml and ci.yml.
set pin 2916e0854b1f01f283918bc6c520b134d752214d
set repo https://github.com/beetlebugorg/flight-manual

set root [file dirname [file dirname [file normalize [info script]]]]
set fm ""
set out ""
set runner [info nameofexecutable]
set fmRunner ""
set keep 0
set usage "usage: site.tcl ?-fm DIR? ?-runner FILE? ?-fm-runner FILE? ?-keep? OUT"
for {set i 0} {$i < [llength $argv]} {incr i} {
    set a [lindex $argv $i]
    if {$a eq "-fm"} {
        set fm [file normalize [lindex $argv [incr i]]]
    } elseif {$a eq "-runner"} {
        set runner [file normalize [lindex $argv [incr i]]]
    } elseif {$a eq "-fm-runner"} {
        set fmRunner [lindex $argv [incr i]]
        if {[string first / $fmRunner] >= 0} { set fmRunner [file normalize $fmRunner] }
    } elseif {$a eq "-keep"} {
        set keep 1
    } elseif {$out eq "" && ![string match -* $a]} {
        set out [file normalize $a]
    } else {
        puts stderr $usage
        exit 2
    }
}
if {$out eq ""} {
    puts stderr $usage
    exit 2
}

proc fail {message} {
    puts stderr "site: $message"
    exit 1
}

# Runs a program and gives its output. An error ends the tool.
proc run {args} {
    if {[catch {exec {*}$args 2>@1} text]} {
        fail "[lindex $args 0] failed:\n$text"
    }
    return $text
}

# Flight Manual at the commit of the pin, with git.
if {$fm eq ""} {
    set fm [file join $root zig-out fm-tool]
    set have ""
    if {[file isdirectory [file join $fm .git]]} {
        catch {exec git -C $fm rev-parse HEAD 2>@1} have
    }
    if {$have ne $pin} {
        file delete -force $fm
        file mkdir $fm
        run git -C $fm init -q
        run git -C $fm fetch -q --depth 1 $repo $pin
        run git -C $fm checkout -q FETCH_HEAD
    }
}
if {![file isfile [file join $fm main.tcl]]} { fail "no main.tcl in $fm" }

# The files that tools make, which are not in git (ztk#2327):
# bindings/langs.json of api-gen, and docs/cli.md from the help texts
# of the ztk program.
if {!$keep || ![file isfile [file join $root bindings langs.json]]} {
    run zig build bindings
    set text [run sh [file join $root tools cli-doc.sh] $runner]
    set f [open [file join $root docs cli.md] w]
    fconfigure $f -encoding utf-8 -translation lf
    puts $f $text
    close $f
}

# The files of zig-out/fm.
if {!$keep || ![file isfile [file join $root zig-out fm sizes.txt]]} {
    puts [run $runner --headless --allow interp,exec,file,channels,event,package,clock,env \
        [file join $root tools site-prepare.tcl] [file join $root zig-out fm]]
}

# The cache of SITE_CACHE, or "".
set cache ""
if {[info exists ::env(SITE_CACHE)] && $::env(SITE_CACHE) ne ""} {
    set cache [file normalize $::env(SITE_CACHE)]
    file mkdir [file join $cache fm] [file join $cache webp]
    set ::env(SITE_WEBP_CACHE) [file join $cache webp]
}

# Copies the files of the folder `from` into the folder `to`, in place
# of the files there.
proc copyFiles {from to} {
    file mkdir $to
    foreach f [glob -nocomplain -types f -directory $to *] { file delete $f }
    foreach f [glob -nocomplain -types f -directory $from *] {
        file copy -force $f [file join $to [file tail $f]]
    }
}

# The site. The plugin gets the capability `file` of the site file, so
# Flight Manual needs no exec.
if {$cache ne ""} { copyFiles [file join $cache fm] [file join $root .fm-cache] }
if {$fmRunner eq ""} { set fmRunner $runner }
# The ztk program gets --headless, and a ztcl program --tclsh, for argv.
set mode [expr {[string match ztk* [file tail $fmRunner]] ? "--headless" : "--tclsh"}]
puts [run $fmRunner --allow interp,file,channels,package,clock $mode [file join $fm main.tcl] \
    build -site [file join $root docs site fm site.fm] -root $root $out]
if {$cache ne ""} { copyFiles [file join $root .fm-cache] [file join $cache fm] }
puts [run $runner --headless --allow file,channels,env,exec [file join $root tools site-webp.tcl] $out -jobs 4]
exit
