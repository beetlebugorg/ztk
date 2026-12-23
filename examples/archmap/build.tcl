# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The build step of the architecture map: a description and a source tree
#! in, one data file for the page out.
#!
#!   ztk --headless --allow interp,file,channels build.tcl DESCRIPTION ROOT OUT ?-repo URL? ?-commit ID?
#!
#! The description has seven words: title, box, says, code, show, arrow, and
#! strict (README.md). It runs in a safe child interpreter that has no other
#! command. A path of `code` is a file, a folder, or a pattern such as
#! `src/jit*.zig`. A file belongs to the box with the longest path that fits,
#! so a box can take one file out of the folder of another box.
#!
#! The step stops, and lists every fault, when the description is not true:
#!   - a `code` fits no file, or a box has no file and shows no function;
#!   - `show` names a function or a type that is gone, or is there two times;
#!   - a `.zig` file of the folders that the description names is in no box;
#!   - an arrow has no proof. A proof is an import between its two boxes, in
#!     either direction, or one file that imports both of them, since such a
#!     file can hand the result of one box to the other. After `strict`, an import between two boxes of one level
#!     with no arrow is a fault too.
#! A test file (`*_test.zig`, `*_tests.zig`, or in a folder `tests`) needs no box. Its tests
#! count for the box that has its folder.
#!
#! The imports come from the text: `@import("x.zig")` is a path, and
#! `@import("x")` is a module, whose file is in build.zig, else x/x.zig.
#!
#! OUT is a dict: format, title, says, repo, commit, and `boxes`, a dict
#! from the path of a box (`read/source`, the root is `/`) to a dict of
#! title, says, kids, arrows ({from to text} ...), files, lines, tests,
#! names (the files of the box itself, {path lines} ...), uses, usedby, code (the paths), and show ({file name line text} ...).

namespace eval build {
    variable faults {}
    variable boxes {}
    variable here {}
    variable root .
    variable about {}
    variable strict 0
}

proc build::fault text { lappend ::build::faults $text }

# ---- the words of a description ----

proc build::word_title {name {says ""}} {
    variable about
    set about [dict create title $name says $says]
}

proc build::word_box {name title {body ""}} {
    variable here
    variable boxes
    variable child
    if {![regexp {^[a-z][a-z0-9-]*$} $name]} { error "bad name of a box \"$name\": use small letters, digits, and -" }
    set path [string trimleft $here/$name /]
    if {[dict exists $boxes $path]} { error "the box \"$path\" is there two times" }
    dict set boxes $path [dict create title $title says "" kids {} arrows {} code {} show {}]
    dict with boxes [expr {$here eq "" ? "/" : $here}] { lappend kids $name }
    set old $here
    set here $path
    try { interp eval $child $body } finally { set here $old }
}

proc build::add {key value} {
    variable here
    variable boxes
    set at [expr {$here eq "" ? "/" : $here}]
    set l [dict get $boxes $at $key]
    lappend l $value
    dict set boxes $at $key $l
}

proc build::word_says text {
    variable here
    variable boxes
    if {$here eq ""} { error "says belongs in a box" }
    dict set boxes $here says $text
}

proc build::word_code args { foreach p $args { add code $p } }
proc build::word_show {file name} { add show [list $file $name] }
proc build::word_strict {} { set ::build::strict 1 }
proc build::word_arrow {from to {text ""}} { add arrows [list $from $to $text] }

proc build::describe file {
    variable boxes
    variable child
    set boxes [dict create / [dict create title "" says "" kids {} arrows {} code {} show {}]]
    set child [interp create -safe]
    foreach c [interp eval $child {info commands}] { interp hide $child $c }
    foreach w {title box says code show arrow strict} { interp alias $child $w {} ::build::word_$w }
    interp eval $child [slurp $file]
    interp delete $child
}

# ---- the source tree ----

proc build::slurp file {
    set f [open $file]
    fconfigure $f -encoding utf-8
    try { read $f } finally { close $f }
}

# The source files below a folder, as paths from the root.
proc build::walk dir {
    variable root
    set out {}
    foreach p [lsort [glob -nocomplain -directory $root/$dir -tails *]] {
        if {[file isdirectory $root/$dir/$p]} {
            lappend out {*}[walk $dir/$p]
        } elseif {[file extension $p] in {.zig .c .h .tcl .lua}} {
            lappend out $dir/$p
        }
    }
    return $out
}

# The module names of build.zig. A module is a variable with a source file,
# and `.name = "x", .module = VAR` or `addImport("x", VAR)` names it.
proc build::modules {} {
    variable root
    set out {}
    if {![file exists $root/build.zig]} { return $out }
    set text [slurp $root/build.zig]
    set vars {}
    foreach {- var body} [regexp -all -inline {const (\w+) = [^;]*?\.root_source_file = b\.path\("([^"]+)"} $text] {
        dict set vars $var $body
    }
    foreach {- name var} [regexp -all -inline {\.name = "(\w+)", \.module = (\w+)} $text] {
        if {[dict exists $vars $var]} { dict set out $name [dict get $vars $var] }
    }
    foreach {- name var} [regexp -all -inline {addImport\("(\w+)", (\w+)\)} $text] {
        if {[dict exists $vars $var]} { dict set out $name [dict get $vars $var] }
    }
    return $out
}

# The files that one file imports.
proc build::imports {file text modules known} {
    set out {}
    foreach line [split $text \n] {
        if {[string match {//*} [string trimleft $line]]} continue
        foreach {- name} [regexp -all -inline {@import\("([^"]+)"\)} $line] {
            if {[string match *.zig $name]} {
                set to [normal [file dirname $file]/$name]
            } elseif {[dict exists $modules $name]} {
                set to [dict get $modules $name]
            } else {
                set to src/$name/$name.zig
                if {![dict exists $known $to]} { set to src/$name.zig }
            }
            if {[dict exists $known $to]} { dict set out $to 1 }
        }
    }
    dict keys $out
}

# A path with its `..` worked out.
proc build::normal path {
    set out {}
    foreach p [split $path /] {
        if {$p eq ".." && [llength $out]} { set out [lrange $out 0 end-1] } elseif {$p ni {. ""}} { lappend out $p }
    }
    join $out /
}

# The function or the type NAME of a Zig file with its `///` comment, as
# {line text}. `Type.name` is a function in a type. `zig fmt` puts the
# closing brace under the first letter of the definition.
proc build::definition {text name} {
    set lines [split $text \n]
    set from 0
    set to [llength $lines]
    foreach part [split $name .] {
        set l {}
        set i $from
        foreach line [lrange $lines $from $to-1] {
            if {[regexp "^\\s*(pub )?((export|extern|inline|noinline) (\"\\w+\" )?)*fn ${part}\\(" $line]
                || [regexp "^\\s*(pub )?const ${part} = (extern |packed )?(struct|union|enum|opaque)\\M" $line]} { lappend l $i }
            incr i
        }
        if {![llength $l]} { error "has no function or type $name" }
        # A name at the start of the line wins over a name in a type.
        set top [lmap i $l { if {[string match { *} [lindex $lines $i]]} continue; set i }]
        if {[llength $l] > 1 && [llength $top] == 1} { set l $top }
        if {[llength $l] > 1} { error "has $name [llength $l] times, name one as Type.$name" }
        set from [lindex $l 0]
        regexp {^\s*} [lindex $lines $from] indent
        set to $from
        if {[string index [string trimright [lindex $lines $from]] end] ni {\} ;}} {
            while {$to < [llength $lines] - 1 && [lindex $lines $to] ni [list "$indent\}" "$indent\};"]} { incr to }
        }
        set start $from
        incr from
        incr to
    }
    set end [expr {$to - 1}]
    while {$start > 0 && [string match {///*} [string trimleft [lindex $lines $start-1]]]} { incr start -1 }
    set n [string length $indent]
    list [expr {$start + 1}] [join [lmap l [lrange $lines $start $end] { string range $l $n end }] \n]
}

# ---- the facts and the check ----

# If a file fits a path of `code`. A * of a pattern stays in its folder.
proc build::fits {path file} {
    if {[string match */ $path]} { return [expr {[string first $path $file] == 0}] }
    if {$path eq $file} { return 1 }
    expr {[string first * $path] >= 0 && [string match $path $file]
        && [llength [split $path /]] == [llength [split $file /]]}
}

# The box of a file: the longest path of a `code` that fits.
proc build::owner file {
    variable claims
    set best ""
    set len 0
    dict for {path box} $claims {
        if {[string length $path] > $len && [fits $path $file]} {
            set best $box
            set len [string length $path]
        }
    }
    return $best
}

proc build::is_test file { expr {[regexp {(_|/)tests?\.zig$} $file] || "tests" in [split $file /]} }

# The kids of the first common parent of two boxes: {parent kid kid}, or
# an empty list when one box is in the other one.
proc build::part {a b} {
    set x [split $a /]
    set y [split $b /]
    set i 0
    while {$i < [llength $x] && $i < [llength $y] && [lindex $x $i] eq [lindex $y $i]} { incr i }
    if {$i == [llength $x] || $i == [llength $y]} { return {} }
    set up [join [lrange $x 0 $i-1] /]
    list [expr {$up eq "" ? "/" : $up}] [lindex $x $i] [lindex $y $i]
}

proc build::facts {} {
    variable boxes
    variable root
    variable strict
    variable claims {}
    dict for {path b} $boxes {
        foreach p [dict get $b code] {
            if {[file isdirectory $root/$p] && ![string match */ $p]} { append p / }
            # An inner box takes the path over from the box around it.
            if {[dict exists $claims $p] && [string first [dict get $claims $p]/ $path] != 0} {
                fault "$p is in two boxes, [dict get $claims $p] and $path"
            }
            dict set claims $p $path
        }
        foreach a [dict get $b arrows] {
            foreach end [lrange $a 0 1] {
                if {$end ni [dict get $b kids]} { fault "an arrow of $path names the box \"$end\", which is not there" }
            }
        }
    }
    set top {}
    foreach p [dict keys $claims] { dict set top [lindex [split $p /] 0] 1 }
    set texts {}
    foreach dir [dict keys $top] {
        if {[file isdirectory $root/$dir]} { foreach f [walk $dir] { dict set texts $f [slurp $root/$f] } }
    }
    dict for {p path} $claims {
        set some 0
        foreach f [dict keys $texts] { if {[fits $p $f]} { set some 1; break } }
        if {!$some} { fault "box $path: there is no $p" }
    }

    # The counts of a file go to its box and to each box around it.
    dict for {path b} $boxes { dict set boxes $path [dict merge $b {files 0 lines 0 tests 0 names {} uses {} usedby {}}] }
    set owners {}
    dict for {f text} $texts {
        set box [owner $f]
        set checks [regexp -all -line {^\s*test ("|\{|\w)} $text]
        set count [expr {[llength [split $text \n]] - 1}]
        set one 1
        if {[is_test $f]} {
            if {$box eq ""} continue
            set count 0
            set one 0
        } elseif {$box eq ""} {
            if {[file extension $f] eq ".zig"} { fault "$f is in no box" }
            continue
        } else {
            dict set owners $f $box
            dict with boxes $box { lappend names [list $f $count] }
        }
        set up [split $box /]
        while 1 {
            set at [expr {[llength $up] ? [join $up /] : "/"}]
            dict with boxes $at { incr files $one; incr lines $count; incr tests $checks }
            if {![llength $up]} break
            set up [lrange $up 0 end-1]
        }
    }

    dict for {path b} $boxes { dict set boxes $path names [lsort -integer -decreasing -index 1 [dict get $b names]] }

    # The imports between two boxes of one level.
    set modules [modules]
    set edges {}
    set handed {}
    dict for {f box} $owners {
        set used {}
        foreach to [imports $f [dict get $texts $f] $modules $texts] {
            if {![dict exists $owners $to]} continue
            foreach o [dict keys $used] {
                set part [part $o [dict get $owners $to]]
                if {[llength $part]} { dict set handed $part 1 }
            }
            dict set used [dict get $owners $to] 1
            set part [part $box [dict get $owners $to]]
            if {[llength $part]} { dict lappend edges $part "$f imports $to" }
        }
    }
    dict for {part why} $edges {
        lassign $part up a b
        set pre [expr {$up eq "/" ? "" : "$up/"}]
        dict with boxes $pre$a { if {$b ni $uses} { lappend uses $b } }
        dict with boxes $pre$b { if {$a ni $usedby} { lappend usedby $a } }
        if {!$strict} continue
        set arrows [lmap e [dict get $boxes $up arrows] { lrange $e 0 1 }]
        if {[list $a $b] ni $arrows && [list $b $a] ni $arrows} {
            fault "$pre$a uses $pre$b, and no arrow shows it ([lindex $why 0][expr {[llength $why] > 1 ? ", and [expr {[llength $why] - 1}] more" : ""}])"
        }
    }
    dict for {path b} $boxes {
        foreach e [dict get $b arrows] {
            lassign $e from to
            if {$from ni [dict get $b kids] || $to ni [dict get $b kids]} continue
            set one [list $path $from $to]
            set two [list $path $to $from]
            if {!([dict exists $edges $one] || [dict exists $edges $two] || [dict exists $handed $one] || [dict exists $handed $two])} {
                fault "the arrow from $from to $to of $path has no proof: no import between the two boxes, and no file imports both"
            }
        }
    }

    # The functions to show.
    dict for {path b} $boxes {
        set out {}
        foreach s [dict get $b show] {
            lassign $s file name
            if {![file exists $root/$file]} { fault "box $path: there is no $file"; continue }
            if {[catch { definition [slurp $root/$file] $name } f]} { fault "box $path: $file $f"; continue }
            lappend out [list $file $name {*}$f]
        }
        dict set boxes $path show $out
        if {$path ne "/" && [dict get $b says] eq ""} { fault "box $path: it says nothing" }
        if {$path ne "/" && [dict get $boxes $path files] == 0 && ![llength $out]} { fault "box $path: it has no file and shows no function" }
    }
}

proc build::main argv {
    variable root
    variable boxes
    variable about
    variable faults
    if {[llength $argv] < 3} { puts stderr "usage: build.tcl DESCRIPTION ROOT OUT ?-repo URL? ?-commit ID?"; exit 2 }
    lassign $argv file root out
    set opts [dict merge {-repo "" -commit ""} [lrange $argv 3 end]]
    describe $file
    facts
    if {[llength $faults]} {
        puts stderr "archmap: [llength $faults] faults in $file"
        foreach f $faults { puts stderr "  $f" }
        exit 1
    }
    set f [open $out w]
    fconfigure $f -encoding utf-8
    puts $f [dict merge {format 1} $about [dict create repo [dict get $opts -repo] commit [dict get $opts -commit] boxes $boxes]]
    close $f
    puts "archmap: [expr {[dict size $boxes] - 1}] boxes, [dict get $boxes / files] files, [dict get $boxes / lines] lines"
}

build::main $argv
exit
