# SPDX-License-Identifier: BSD-2-Clause
#
# Builds the docs site with Flight Manual (beetlebugorg/flight-manual). The
# site file, the list of pages, the page template, and the plugin of the
# site are in docs/site/fm/. Flight Manual is only the tool, at a pinned
# commit. The tool:
#
# 1. gets Flight Manual at the commit of `pin` below into
#    zig-out/fm-tool, or uses the checkout of -fm DIR. (build-docs.py
#    keeps its own pin in zig-out/flight-manual.)
# 2. writes the files that the plugin reads into zig-out/fm with
#    tools/site-prepare.tcl, unless -keep is given and they exist;
# 3. builds the site into OUT with the `ztk` program that runs this tool,
#    or the program of -runner FILE.
#
#   zig-out/bin/ztk --headless --allow interp,exec,file,channels,event,package,clock \
#       tools/site.tcl ?-fm DIR? ?-runner FILE? ?-keep? OUT
#
# The model of the search by meaning trains in the runner, so a release
# build is faster. For the live examples, the games, and play/, build the
# web build first: `zig build wasm`.

# The commit of Flight Manual that builds the site. A site that needs a
# newer Flight Manual goes in with a change of this pin.
set pin 359dc7759853a7bc6c731f018524d782bda2f559
set repo https://github.com/beetlebugorg/flight-manual

set root [file dirname [file dirname [file normalize [info script]]]]
set fm ""
set out ""
set runner [info nameofexecutable]
set keep 0
set usage "usage: site.tcl ?-fm DIR? ?-runner FILE? ?-keep? OUT"
for {set i 0} {$i < [llength $argv]} {incr i} {
    set a [lindex $argv $i]
    if {$a eq "-fm"} {
        set fm [file normalize [lindex $argv [incr i]]]
    } elseif {$a eq "-runner"} {
        set runner [file normalize [lindex $argv [incr i]]]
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

# The files of zig-out/fm.
if {!$keep || ![file isfile [file join $root zig-out fm sizes.txt]]} {
    puts [run $runner --headless --allow interp,exec,file,channels,event,package,clock \
        [file join $root tools site-prepare.tcl] [file join $root zig-out fm]]
}

# The site. The plugin gets the capability `file` of the site file, so
# Flight Manual needs no exec.
puts [run $runner --headless --allow interp,file,channels,package,clock [file join $fm main.tcl] \
    build -site [file join $root docs site fm site.fm] -root $root $out]
exit
