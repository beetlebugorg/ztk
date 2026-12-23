# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The differential fuzzer of the Tk commands (ztk#2400).
#
#   zig-out/bin/ztk --headless --allow interp,exec,file,channels,event,clock,env \
#       tools/tk-fuzz.tcl ?-seed N? ?-random N? ?-accept? ?-only NAMES?
#       ?-wish86 PATH? ?-wish91 PATH? ?-diff FILE?
#
# The list of commands, their subcommands, and the options of each widget
# with their types come from the command reference (docs/reference/), read
# with the procs of tools/refdoc.tcl. The ztk:: commands, the dialogs, and
# the commands that wait or change the process are not made.
#
# Each call is a setup and a command. The setup is empty, or the class of
# a widget that the worker makes as .w before the call. The fixed calls:
# each command alone, with each shape, and with too many words; each
# subcommand alone and with each shape; each widget made
# with each value of each of its options, from the type of the option (a
# color, a screen distance such as 1c and 2.5p, a cursor, a relief, an
# anchor, and a bad value of each); and cget of each option. The seed of
# -random gives more calls, each a random mix of the shapes.
#
# The same script is the worker: with -worker FILE it reads one call for
# each line of FILE (each word as hex of UTF-8), destroys the children of
# ".", makes the widget of the setup, runs the command in a catch, and
# prints its return code, its result, and its -errorcode. The driver runs
# the worker in ztk --headless with the classic theme at the levels 8.6 and
# 9.1, and in wish 8.6 and wish 9.1 under xvfb-run when they are found.
# On Windows ztk runs as win32, wish runs with no xvfb-run, and the record
# is tests/tk-fuzz-win.tsv. Give -wish86 and -wish91 there: wish 8.6.16
# and wish 9.1.0, each built from the tags core-8-6-16 and core-9-1-0
# of Tcl and Tk with nmake -f makefile.vc release and install.
#
# The fixed calls are in the record tests/tk-fuzz.tsv: the level, the
# setup, the call, the result of ztk, and "same" or "differs" from the
# wish of that level ("-" with no wish). The result of a line that is the
# same as wish is its CRC-32; a result longer than 40 characters is its
# length and its CRC-32. A call of an extension of ztk that wish lacks has
# the state "extension" in place of "differs": it is not in the count of
# the calls that differ, and it keeps the state while it differs. A call
# whose result comes from the host (the display, the window manager, the
# fonts and their metrics, the scaling, the clock) has the state
# "environment", also when wish gives the same: a check showed that ztk
# agrees with its own host there, as docs/dev/tk-fuzz-environment.md
# records. Run with a UTF-8 locale: wish cannot open a name such as hé中
# in the C locale. Any change of a line is a failure;
# -accept writes the new file. A random call that differs from wish is a
# failure when its command has no "differs" line in the record. Each
# failure prints a line FAIL; the last line has the counts. -diff FILE
# writes each fixed call that differs from wish, with the full result of
# ztk and of wish.

namespace eval tkfuzz {
    variable root [file dirname [file dirname [file normalize [info script]]]]
    variable record [file join $root tests tk-fuzz.tsv]
    # A wait, a dialog, a grab of the display, or a change of the process.
    variable DENY {tkwait tk_chooseColor tk_chooseDirectory tk_getOpenFile
        tk_getSaveFile tk_messageBox tk_popup grab destroy bell clipboard
        selection send tk::pkgconfig}
    # The subcommands that wait, open a window of the host, or give the
    # time of the run (postscript).
    variable DENYSUB {{wm forget} {wm manage} {tk accessible} {tk attribtable}
        {tk fontchooser} {event generate} {font families} {tk systray}
        {tk sysnotify} {tk print} {tk scaling} {.w postscript} {menu post} {menu postcascade}}
    variable SHAPES
    set SHAPES [list {} x 99999999999999999999 1.5 -1 end-1 "hé中" \
        -no_such_option red 10 1c -3 .w .]
    # The values of an option, from its type in the reference.
    variable VALUES {
        color {red #123456 #zz {}}
        {screen distance} {10 1c 2.5p -3 x}
        relief {sunken flat bad}
        anchor {nw center bad}
        cursor {watch {} bad}
        {cursor name} {watch {} bad}
        boolean {1 no maybe}
        integer {3 -1 1.5 x}
        number {2.5 -1 x}
        double {2.5 x}
        font {{Helvetica 12} {} {Helvetica x}}
        justify {left right bad}
        orientation {horizontal vertical bad}
        state {normal disabled bad}
    }
}

# ---- The worker -----------------------------------------------------------

if {[lindex [split [info tclversion] .] 0] >= 9} {
    proc tkfuzz::hex {s} {binary encode hex [encoding convertto -profile tcl8 utf-8 $s]}
    proc tkfuzz::unhex {h} {encoding convertfrom -profile tcl8 utf-8 [binary decode hex $h]}
} else {
    proc tkfuzz::hex {s} {binary encode hex [encoding convertto utf-8 $s]}
    proc tkfuzz::unhex {h} {encoding convertfrom utf-8 [binary decode hex $h]}
}

proc tkfuzz::worker {path} {
    catch {ztk::style theme classic}
    wm geometry . 200x200+0+0
    update
    set f [open $path r]
    fconfigure $f -encoding utf-8
    fconfigure stdout -translation lf -encoding utf-8
    while {[gets $f line] >= 0} {
        set words {}
        foreach w $line { lappend words [unhex $w] }
        set setup [lindex $words 0]
        set call [lrange $words 1 end]
        catch {destroy {*}[winfo children .]}
        catch {unset ::no_such_var}
        set code 0
        set r ""
        set o {}
        if {$setup ne ""} { set code [catch {$setup .w} r o] }
        if {$code == 0} { set code [catch {uplevel #0 $call} r o] }
        set ec ""
        if {$code == 1 && [dict exists $o -errorcode]} { set ec [dict get $o -errorcode] }
        puts [list $code [hex $r] [hex $ec]]
        flush stdout
    }
    close $f
    exit 0
}

if {[lindex $argv 0] eq "-worker"} {
    tkfuzz::worker [lindex $argv 1]
}

# ---- The driver -----------------------------------------------------------

# The entries of the reference: a list of {name kind subs options}, where
# options is a list of {name type}.
proc tkfuzz::entries {only} {
    variable root
    variable DENY
    uplevel #0 [list source [file join $root tools refdoc.tcl]]
    set out {}
    foreach e [refdoc::loadall] {
        set name [refdoc::get $e name]
        if {[string match ztk::* $name] || $name in $DENY} continue
        if {[llength $only] && $name ni $only} continue
        set subs {}
        foreach s [refdoc::get $e subs] {
            set n [refdoc::get $s name]
            if {[string is alpha -strict $n] && $n ni $subs} { lappend subs $n }
        }
        set opts {}
        foreach o [refdoc::get $e options] {
            lappend opts [list [refdoc::get $o name] [refdoc::get $o type]]
        }
        lappend out [list $name [refdoc::get $e kind] $subs $opts]
    }
    return $out
}

proc tkfuzz::denied {call} {
    variable DENYSUB
    foreach d $DENYSUB {
        if {[lrange $call 0 1] eq $d} { return 1 }
    }
    return 0
}

proc tkfuzz::values {type} {
    variable VALUES
    if {[dict exists $VALUES $type]} { return [dict get $VALUES $type] }
    return {x 1 -1 {}}
}

# The fixed calls: a list of {setup call}.
proc tkfuzz::fixed {entries} {
    variable SHAPES
    set out {}
    set n [llength $SHAPES]
    foreach e $entries {
        lassign $e name kind subs opts
        if {$kind eq "widget"} {
            lappend out [list {} [list $name .w]]
            lappend out [list {} [list $name .w -no_such_option 1]]
            foreach o $opts {
                lassign $o opt type
                foreach v [values $type] { lappend out [list {} [list $name .w $opt $v]] }
                lappend out [list $name [list .w cget $opt]]
            }
            lappend out [list $name [list .w]]
            lappend out [list $name [list .w configure]]
            lappend out [list $name [list .w no_such_subcommand]]
            foreach sub $subs {
                if {$sub in {configure cget} || [denied [list .w $sub]]} continue
                lappend out [list $name [list .w $sub]]
                foreach sh $SHAPES { lappend out [list $name [list .w $sub $sh]] }
            }
            continue
        }
        foreach s $SHAPES { lappend out [list {} [concat [list $name] [expr {$s eq "" ? {} : [list $s]}]]] }
        lappend out [list {} [list $name a b c d e f g h]]
        foreach sub $subs {
            if {[denied [list $name $sub]]} continue
            lappend out [list {} [list $name $sub]]
            foreach sh $SHAPES { lappend out [list {} [list $name $sub $sh]] }
        }
    }
    return $out
}

# A small random generator, the same on each engine: a linear congruence.
proc tkfuzz::rand {n} {
    variable state
    set state [expr {($state * 6364136223846793005 + 1442695040888963407) % 18446744073709551616}]
    return [expr {($state >> 33) % $n}]
}

proc tkfuzz::random {entries count} {
    variable SHAPES
    set out {}
    while {[llength $out] < $count} {
        lassign [lindex $entries [rand [llength $entries]]] name kind subs opts
        if {$kind eq "widget"} {
            set setup $name
            set call [list .w]
        } else {
            set setup {}
            set call [list $name]
        }
        if {[llength $subs] && [rand 10] < 8} { lappend call [lindex $subs [rand [llength $subs]]] }
        if {[llength $opts] && [rand 10] < 3} {
            set o [lindex $opts [rand [llength $opts]]]
            lappend call [lindex $o 0]
            set vs [values [lindex $o 1]]
            lappend call [lindex $vs [rand [llength $vs]]]
        }
        set m [rand 4]
        for {set j 0} {$j < $m} {incr j} {
            switch [rand 3] {
                0 { lappend call [expr {[rand 41] - 20}] }
                default { lappend call [lindex $SHAPES [rand [llength $SHAPES]]] }
            }
        }
        if {[denied [lrange $call 0 1]]} continue
        lappend out [list $setup $call]
    }
    return $out
}

# Runs a list of jobs {prog calls} at the same time, and gives the results
# of each job: a list of {code result errorcode} for each call. A program
# that crashes or stops on a call gives the result {crash} for that call,
# and a new worker goes on with the next one.
proc tkfuzz::runAll {jobs} {
    variable jobs_left
    variable job
    set jobs_left 0
    set k 0
    foreach j $jobs {
        lassign $j prog calls
        set job($k,prog) $prog
        set job($k,calls) $calls
        set job($k,out) {}
        start $k
        incr jobs_left
        incr k
    }
    while {$jobs_left > 0} { vwait [namespace current]::jobs_left }
    set res {}
    for {set i 0} {$i < $k} {incr i} {
        if {[info exists job($i,error)]} {
            set e $job($i,error)
            array unset job
            return -code error $e
        }
        lappend res $job($i,out)
    }
    array unset job
    return $res
}

proc tkfuzz::start {k} {
    variable job
    set path [file join [pwd] .tk-fuzz-[pid]-$k.txt]
    set job($k,path) $path
    set f [open $path w]
    fconfigure $f -encoding utf-8 -translation lf
    foreach c [lrange $job($k,calls) [llength $job($k,out)] end] {
        lassign $c setup call
        set line [list [hex $setup]]
        foreach w $call { lappend line [hex $w] }
        puts $f $line
    }
    close $f
    set ch [open |[list {*}$job($k,prog) [info script] -worker $path 2>@1] r]
    fconfigure $ch -blocking 0 -translation lf
    set job($k,text) ""
    set job($k,ch) $ch
    fileevent $ch readable [list [namespace current]::collect $k $ch]
    watch $k
}

# A worker that prints nothing for 10 seconds is in a loop: the call gets
# the result {timeout}, and the worker stops.
proc tkfuzz::watch {k} {
    variable job
    catch {after cancel $job($k,timer)}
    set job($k,timer) [after 10000 [list [namespace current]::stuck $k]]
}

proc tkfuzz::stuck {k} {
    variable job
    set job($k,stuck) 1
    catch {exec pkill -KILL -f $job($k,path)}
}

proc tkfuzz::collect {k ch} {
    variable job
    variable jobs_left
    append job($k,text) [read $ch]
    if {![eof $ch]} {
        watch $k
        return
    }
    catch {after cancel $job($k,timer)}
    fconfigure $ch -blocking 1
    catch {close $ch}
    foreach line [split $job($k,text) \n] {
        if {[catch {llength $line} n] || $n != 3 || ![string is integer -strict [lindex $line 0]]} continue
        if {![string is xdigit [lindex $line 1]] || ![string is xdigit [lindex $line 2]]} continue
        lassign $line code r ec
        lappend job($k,out) [list $code [nohome [unhex $r]] [unhex $ec]]
    }
    file delete $job($k,path)
    set n [llength $job($k,calls)]
    if {[llength $job($k,out)] < $n} {
        set what [expr {[info exists job($k,stuck)] ? "timeout" : "crash"}]
        unset -nocomplain job($k,stuck)
        lappend job($k,out) [list $what {} {}]
        if {[llength $job($k,out)] < $n} {
            start $k
            return
        }
    }
    incr jobs_left -1
}

# On Windows, a result with the folder of the user has %USERPROFILE% in
# its place: the record is the same for each user, and has no local path.
proc tkfuzz::nohome {text} {
    if {$::tcl_platform(platform) ne "windows"} { return $text }
    set home [file nativename $::env(USERPROFILE)]
    set map {}
    foreach form [list [string map [list \\ \\\\] $home] $home [string map [list \\ /] $home]] {
        lappend map $form %USERPROFILE%
    }
    return [string map -nocase $map $text]
}

# A result as one field of the record: a result of more than 40
# characters is its length and its CRC-32.
proc tkfuzz::show {res} {
    lassign $res code r ec
    if {[string length $r] > 40} { set r "crc:[string length $r]:[zlib crc32 [encoding convertto utf-8 $r]]" }
    return [string map [list \\ \\\\ \n \\n \t \\t \r \\r \0 \\0] [list $code $r $ec]]
}

# The CRC-32 of a result, for a line that is the same as wish.
proc tkfuzz::crc {res} {
    return "crc:[zlib crc32 [encoding convertto utf-8 [esc $res]]]"
}

# A result in full, to compare with wish.
proc tkfuzz::full {res} {
    return [esc $res]
}

proc tkfuzz::esc {s} {
    return [string map [list \\ \\\\ \n \\n \t \\t \r \\r \0 \\0] $s]
}

# The first of the names in a folder of PATH. On Windows the folders of
# PATH end at a semicolon, and wish is wish86t.exe or wish91.exe: with a
# colon a folder such as C:/bin was split in two, no wish was found, and
# each line kept the state of the record with no comparison.
proc tkfuzz::find {names} {
    set win [expr {$::tcl_platform(platform) eq "windows"}]
    foreach dir [split $::env(PATH) [expr {$win ? ";" : ":"}]] {
        foreach name $names {
            set p [file join $dir [expr {$win ? "$name.exe" : $name}]]
            if {[file executable $p]} { return $p }
        }
    }
    return ""
}

proc tkfuzz::main {argv} {
    variable record
    variable state
    set seed [clock format [clock seconds] -format %Y%m%d -gmt 1]
    set count 0
    set accept 0
    set only {}
    set difffile ""
    set diffs {}
    set wish [dict create 8.6 [find {wish8.6 wish86t wish86}] 9.1 [find {wish9.1 wish91}]]
    for {set i 0} {$i < [llength $argv]} {incr i} {
        set o [lindex $argv $i]
        switch -- $o {
            -seed { set seed [lindex $argv [incr i]] }
            -random { set count [lindex $argv [incr i]] }
            -accept { set accept 1 }
            -only { set only [lindex $argv [incr i]] }
            -diff { set difffile [lindex $argv [incr i]] }
            -wish86 { dict set wish 8.6 [lindex $argv [incr i]] }
            -wish91 { dict set wish 9.1 [lindex $argv [incr i]] }
            default { puts stderr "tk-fuzz: unknown option $o"; return 2 }
        }
    }
    set xvfb [find xvfb-run]
    # On Windows ztk runs as win32 and wish runs with no X server, with
    # the record of Windows.
    set win [expr {$::tcl_platform(platform) eq "windows"}]
    set ws [expr {$win ? "win32" : "x11"}]
    if {$win} { set record [file join $::tkfuzz::root tests tk-fuzz-win.tsv] }
    set entries [entries $only]
    set calls [fixed $entries]
    set state $seed
    set extra [random $entries $count]
    set all [concat $calls $extra]
    set ztk [info nameofexecutable]
    set jobs {}
    foreach v {8.6 9.1} {
        lappend jobs [list [list $ztk --headless --windowingsystem $ws --tcl $v --allow interp] $all]
        if {[dict get $wish $v] ne "" && $win} {
            lappend jobs [list [list [dict get $wish $v]] $all]
        } elseif {[dict get $wish $v] ne "" && $xvfb ne ""} {
            lappend jobs [list [list $xvfb -a [dict get $wish $v]] $all]
        } else {
            puts stderr "tk-fuzz: no wish $v: each line of $v keeps the state of the record"
            dict set wish $v ""
        }
    }
    set bad 0
    set results [runAll $jobs]
    # The old record: its line for each key {level setup call}.
    set old {}
    if {[file exists $record]} {
        set f [open $record r]
        fconfigure $f -encoding utf-8
        foreach l [lrange [split [read $f] \n] 1 end] {
            if {$l ne ""} { dict set old [join [lrange [split $l \t] 0 2] \t] $l }
        }
        close $f
    } elseif {!$accept} {
        puts "FAIL: no record; run with -accept"
        incr bad
    }
    set lines {}
    set diffcmd {}
    set at 0
    set nfixed [llength $calls]
    foreach v {8.6 9.1} {
        set mine [lindex $results $at]
        incr at
        set theirs {}
        if {[dict get $wish $v] ne ""} {
            set theirs [lindex $results $at]
            incr at
        }
        set k 0
        foreach c $all a $mine b $theirs {
            lassign $c setup call
            set key [join [list $v [esc $setup] [esc $call]] \t]
            if {$theirs ne ""} {
                set same [expr {[full $a] eq [full $b] ? "same" : "differs"}]
            } elseif {[dict exists $old $key]} {
                # With no wish, a line keeps the state of the record.
                set same [lindex [split [dict get $old $key] \t] end]
            } else {
                set same -
            }
            # A call of an extension of ztk, which wish lacks, keeps the
            # state "extension" of the record while it differs, and a call
            # of the host keeps the state "environment".
            # The host can agree by chance: a call of the host keeps its
            # state then too, so the record is the same on each host.
            if {[dict exists $old $key]} {
                set was [lindex [split [dict get $old $key] \t] end]
                if {$was eq "environment" || ($was eq "extension" && $same eq "differs")} { set same $was }
            }
            set cmd [expr {$setup ne "" ? $setup : [lindex $call 0]}]
            if {[lindex $b 0] in {timeout crash}} { puts "note: $v wish [lindex $b 0]: [esc $setup] [esc $call]" }
            if {$k < $nfixed} {
                set r [expr {$same eq "same" ? [crc $a] : [show $a]}]
                if {$same in {extension environment}} { dict set diffcmd $v,$cmd 1 }
                set l [join [list $key $r $same] \t]
                lappend lines $l
                if {$same eq "differs"} {
                    dict set diffcmd $v,$cmd 1
                    if {$theirs ne ""} { lappend diffs [join [list $key [full $a] [full $b]] \t] }
                }
                if {$accept} {
                } elseif {![dict exists $old $key]} {
                    if {![llength $only]} { puts "FAIL: a new call: $key"; incr bad }
                } elseif {[dict get $old $key] ne $l} {
                    puts "FAIL: [dict get $old $key]\n   now: $l"
                    incr bad
                }
            } elseif {$same eq "differs" && ![dict exists $diffcmd $v,$cmd]} {
                puts "FAIL: $v random call differs from wish: [esc $setup] [esc $call]: ztk [string range [full $a] 0 300], wish [string range [full $b] 0 300]"
                incr bad
            }
            incr k
        }
    }
    if {$difffile ne ""} {
        set f [open $difffile w]
        fconfigure $f -encoding utf-8 -translation lf
        puts -nonewline $f "[join $diffs \n]\n"
        close $f
    }
    if {$accept} {
        set f [open $record w]
        fconfigure $f -encoding utf-8 -translation lf
        puts $f "# The record of tools/tk-fuzz.tcl: level, setup, call, result of ztk, same as wish."
        # With -only, the lines of the other commands stay as they were.
        set out $lines
        if {[llength $only]} {
            set now {}
            foreach l $lines { dict set now [join [lrange [split $l \t] 0 2] \t] $l }
            set out {}
            dict for {key l} $old {
                if {[dict exists $now $key]} { set l [dict get $now $key]; dict unset now $key }
                lappend out $l
            }
            lappend out {*}[dict values $now]
        }
        puts -nonewline $f "[join $out \n]\n"
        close $f
    }
    set nd [llength [lsearch -all $lines *\tdiffers]]
    set ne [llength [lsearch -all $lines *\textension]]
    set nh [llength [lsearch -all $lines *\tenvironment]]
    puts "tk-fuzz: [llength $calls] fixed calls, [llength $extra] random calls (seed $seed), $nd fixed calls differ from wish, $ne calls of extensions of ztk, $nh calls of the host, $bad failures"
    return [expr {$bad > 0}]
}

exit [tkfuzz::main $argv]
