# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the test files of Tk 8.6.16 or Tk 9.1.0 on ztk, with the headless
# backend and the classic theme, and prints one line for each file.
#
#   tclsh tools/tksuite.tcl [-tag tag] [-ws ws] [-r ztk] [-j jobs] [-o files.tsv] [-p tests.tsv] [file.test ...]
#
#   -tag  The release of Tk: core-8-6-16 (the default) or core-9-1-0.
#       With core-9-1-0, ztk runs in Tcl 9.1 mode (`--tcl 9.1`), and the
#       totals come from real wish 9.1.0 in tools/tksuite-wish91.tsv.
#       The records of 9.1 are docs/dev/tksuite9-files.tsv and
#       docs/dev/tksuite9-tests.tsv.
#   -ws  The result of `tk windowingsystem` in the run: x11 (the
#       default), aqua, or win32. With aqua, the constraints of Aqua
#       hold, and the totals come from real wish on macOS in
#       tools/tksuite-wish-aqua.tsv (ztk#1851). With win32, the
#       constraints of Windows hold, and the totals come from real wish
#       on Windows: tools/tksuite-wish-win.tsv for 8.6.16 and
#       tools/tksuite-wish91-win.tsv for 9.1.0. With aqua, the totals
#       of 9.1.0 are in tools/tksuite-wish91-aqua.tsv (ztk#2387).
#   -r  The ztk program. The default is zig-out/bin/ztk.
#   -j  The count of files that run at the same time. The default is 4.
#   -o  Writes a head with the date and the commit of the run, then one
#       line for each file: `file<TAB>total<TAB>pass<TAB>fail
#       <TAB>skip<TAB>blocked<TAB>status`.
#   With win32 on a Windows host, winWm.test and wm.test run with real
#       windows, with no --headless: a test that only the headless model
#       passes tests nothing of Windows. They run one at a time, after
#       the other files, as they move the focus of the desktop. In a
#       locked session the tests of the focus and of the stacking order
#       skip, with the reason. A host with no desktop session (a service,
#       CI) runs them headless and says so. Such a run, and a run in a
#       locked session, writes no record (-o, -p), also of the other
#       files: the record is one run. The line of each file and the
#       head of -o name the files with real windows.
#   -p  Writes one line for each test: `file<TAB>kind<TAB>name<TAB>detail`.
#       The kind is pass, fail, or skip. The detail is the constraint of
#       a skip, or the codes and the start of the results of a failure.
#       A file that stopped early gets one more line with the kind
#       blocked, the name *, and `count: reason`. The first line is the
#       names of the columns, and the file has no comment lines, so
#       GitHub shows it as a table. In the detail, TESTS is the copy of
#       the tests folder, WORK the folder of the run, ZTK the program,
#       and SRC the source folder of ztk (in a stack of a crash), so two
#       runs give the same lines, with no local path.
#       docs/dev/tksuite-tests.tsv comes from the same run as
#       docs/dev/tksuite-files.tsv (-o).
#
# With no file, it runs each file of the wish counts of the tag
# (tools/tksuite-wish.tsv for 8.6.16), a path relative to the tests
# folder, such as ttk/entry.test.
#
# The repository has no copy of the Tk tests. tools/fetch-tk.tcl fetches
# the tag into .tk-src, and this script checks the commit and the hash
# of the git tree of the tests folder.
#
# tools/tktest.tcl is the tcltest package of the runs. Each file runs in
# its own copy of the tests folder, because the tests write files. The
# total of a file is the count of real wish of the same release. A test that did not run, because the file
# stopped early, is blocked: blocked = total - pass - fail - skip. The
# status of a file is ok, error (the file stopped with an error),
# timeout (after 600 seconds), or the exit status of ztk.
# It needs git, cp, env, and timeout.

set here [file dirname [file normalize [info script]]]
set root [file dirname $here]
set ztk [file join $root zig-out bin ztk]
set jobs 4
set log ""
set plog ""
set tag core-8-6-16
set ws x11
while {[llength $argv] && [string match -* [lindex $argv 0]]} {
    set opt [lindex $argv 0]
    if {$opt eq "--"} {set argv [lrange $argv 1 end]; break}
    if {$opt ni {-tag -ws -r -j -o -p} || [llength $argv] < 2} {exit 2}
    set val [lindex $argv 1]
    switch -- $opt {
        -tag {set tag $val}
        -ws {set ws $val}
        -r {set ztk $val}
        -j {set jobs $val}
        -o {set log $val}
        -p {set plog $val}
    }
    set argv [lrange $argv 2 end]
}
if {[file pathtype $ztk] ne "absolute"} {set ztk [file join [pwd] $ztk]}

# The files that run with real windows (win32 on Windows), and the state
# of the desktop: open, locked, or none. A service or a CI job runs in a
# session with no SESSIONNAME.
set realFiles {}
set desktop none
if {$ws eq "win32" && $tcl_platform(platform) eq "windows"} {
    set realFiles {winWm.test wm.test}
    if {[info exists env(SESSIONNAME)] && $env(SESSIONNAME) ne ""} {
        set desktop open
        # The input desktop of a locked session is the one of the lock
        # screen: OpenInputDesktop or SwitchDesktop fails.
        set ps {Add-Type -Name D -Namespace W -MemberDefinition '[DllImport("user32.dll")] public static extern IntPtr OpenInputDesktop(uint f, bool i, uint a); [DllImport("user32.dll")] public static extern bool SwitchDesktop(IntPtr h); [DllImport("user32.dll")] public static extern bool CloseDesktop(IntPtr h);'; $h = [W.D]::OpenInputDesktop(0, $false, 0x100); if ($h -eq [IntPtr]::Zero) { 'locked' } elseif ([W.D]::SwitchDesktop($h)) { 'open' } else { 'locked' }}
        # A check that fails gives no desktop: the files run headless.
        if {[catch {exec powershell -NoProfile -NonInteractive -Command $ps} l]} {
            set desktop none
        } elseif {[string trim $l] ne "open"} {
            set desktop locked
        }
    }
}
# The way each file ran: real or headless.
array set mode {}
proc isReal {f} {
    expr {$f in $::realFiles && $::desktop ne "none"}
}
# Each tag: the commit, the git tree of the tests folder, the file of
# the wish counts, the Tcl release of ztk, and the name of the release.
set tags {
    core-8-6-16 {9ce7ed45cf35f91e8d77a0d295069f4e9af297f4
        e234d6582806a571c8a611a7d9300f40941e4946 tksuite-wish.tsv 8.6 "Tk 8.6.16"}
    core-9-1-0 {3f45110c0a568b70f2ebd5412f215e87d199bc7d
        c80914be20089cdc236837f10c3c3c3c15b786b7 tksuite-wish91.tsv 9.1 "Tk 9.1.0"}
}
if {![dict exists $tags $tag]} {
    puts stderr "tksuite: -tag must be one of: [dict keys $tags]"
    exit 2
}
lassign [dict get $tags $tag] commit tree wishfile tclmode tkname
if {$ws ni {x11 aqua win32}} {
    puts stderr "tksuite: -ws must be x11, aqua, or win32"
    exit 2
}
if {$ws eq "aqua"} {
    set wishfile [expr {$tag eq "core-8-6-16" ? "tksuite-wish-aqua.tsv" : "tksuite-wish91-aqua.tsv"}]
}
if {$ws eq "win32"} {
    set wishfile [expr {$tag eq "core-8-6-16" ? "tksuite-wish-win.tsv" : "tksuite-wish91-win.tsv"}]
}
set src [exec [info nameofexecutable] [file join $here fetch-tk.tcl] $tag]
set got [join [exec git -C $src rev-parse HEAD HEAD:tests] " "]
if {$got ne "$commit $tree"} {
    puts stderr "tksuite: $src is not the pinned $tkname (commit $commit, tests tree $tree)"
    exit 1
}
set wishtsv [file join $here $wishfile]
if {![file exists $wishtsv]} {
    puts stderr "tksuite: no totals of real wish in tools/$wishfile: make them with tools/tk-run.tcl and a real wish"
    exit 1
}
proc readFile {path} {
    set ch [open $path rb]
    set data [read $ch]
    close $ch
    return $data
}
set wishRows {}
foreach l [split [readFile $wishtsv] \n] {
    if {$l ne "" && ![string match #* $l]} {lappend wishRows [split $l \t]}
}
if {![llength $argv]} {
    foreach r $wishRows {lappend argv [lindex $r 0]}
}

# The work folder: a new folder with a name that no other run has.
set tmp [expr {[info exists env(TMPDIR)] && $env(TMPDIR) ne "" ? $env(TMPDIR) : "/tmp"}]
# On Windows /tmp is a folder of the drive, and cp of a POSIX shell reads
# it as another folder: the temp folder of Windows serves both.
if {$tcl_platform(platform) eq "windows" && ![info exists env(TMPDIR)] && [info exists env(TEMP)]} {
    set tmp [file normalize $env(TEMP)]
}
set work [file join $tmp ztk-tksuite.[pid][format %06d [expr {int(rand() * 1000000)}]]]
file mkdir [file join $work out] [file join $work run]
# The folders of the headless displays hold a Unix socket, and its path
# has a limit: 104 bytes on macOS, where the temp folder alone is about
# 50. So they go in a short folder of /tmp, one for each file by number.
set dispdir [file join $work disp]
if {$tcl_platform(platform) ne "windows"} {
    set dispdir /tmp/ztk-d[pid]
}
file mkdir $dispdir
set dispn 0
proc cleanup {} {
    global work dispdir
    catch {file delete -force -- $dispdir}
    catch {file delete -force -- $work}
}

# Runs a file into out/N.txt and out/N.rc. The tests write files, so the
# file runs in its own copy of the tests folder.
# The launcher of the second app on Windows, built once for the run
# with the zig of the PATH into the work folder.
proc bgProgram {} {
    global work here
    set exe [file join $work tksuite-bg.exe]
    if {![file exists $exe]} {
        exec zig build-exe [file join $here tksuite-bg.zig] -O ReleaseSmall -femit-bin=$exe 2>@1
    }
    return $exe
}

proc runFile {f} {
    global work ztk here src tclmode ws
    set n [string map {/ _} $f]
    set dir [file join $work run $n]
    file mkdir $dir
    exec cp -r $src/tests/. $dir/
    # The tests of a second app (setupbg of constraints.tcl) start the
    # program `bg` of the run: ztk with the same flags on the same
    # headless display, a folder of ZTK_HEADLESS_DISPLAY.
    set flags [list --test-commands --clock real --windowingsystem $ws --tcl $tclmode --allow package,clock,event,env,interp,exec,socket]
    if {[isReal $f]} {
        set ::mode($f) real
    } else {
        set flags [linsert $flags 0 --headless]
        set ::mode($f) headless
    }
    set disp [file join $::dispdir [incr ::dispn]]
    file mkdir $disp
    set bgenv {}
    if {$::tcl_platform(platform) eq "windows"} {
        # ztcl runs no .cmd file with arguments, so the second app is the
        # program of tools/tksuite-bg.zig, which reads ztk and its flags
        # from a file.
        set bg [bgProgram]
        set args [file join $::dispdir $::dispn.args]
        set fd [open $args w]
        puts $fd [join [list [file normalize $ztk] {*}$flags] \n]
        close $fd
        set bgenv [list ZTK_TEST_BG_ARGS=$args]
        if {$::mode($f) eq "real" && $::desktop eq "locked"} {lappend bgenv ZTK_SUITE_LOCKED=1}
    } else {
        set bg [file join $::dispdir $::dispn.sh]
        set fd [open $bg w]
        puts $fd "#!/bin/sh\nexec '[join [list $ztk {*}$flags] {' '}]' \"\$@\""
        close $fd
        file attributes $bg -permissions 0755
    }
    set old [pwd]
    cd $dir
    # A fixed DISPLAY gives the same constraint haveDISPLAY on each
    # machine, so the counts do not depend on the shell of the run.
    # Tk skips the tests of failsOnUbuntu when CI is set, as GitHub does.
    set ch [open |[list env -u CI {*}$bgenv HOME=$dir DISPLAY=:0 ZTK_FILE_DIALOGS=0 ZTK_HEADLESS_DISPLAY=$disp ZTK_TEST_INTERPRETER=$bg timeout -k 5 600 $ztk {*}$flags \
        [file join $here tktest.tcl] $f < $::null 2>@1] r]
    cd $old
    fconfigure $ch -translation binary -blocking 0
    set out [open [file join $work out $n.txt] wb]
    fileevent $ch readable [list pump $ch $out $n $dir]
}

proc pump {ch out n dir} {
    global work running
    puts -nonewline $out [read $ch]
    if {![eof $ch]} return
    fconfigure $ch -blocking 1
    set rc 0
    if {[catch {close $ch} msg opts]} {
        set code [dict get $opts -errorcode]
        if {[lindex $code 0] eq "CHILDSTATUS"} {set rc [lindex $code 2]} else {set rc 1}
    }
    close $out
    set rcf [open [file join $work out $n.rc] w]
    puts $rcf $rc
    close $rcf
    file delete -force -- $dir
    incr running -1
    set ::realRunning 0
    startNext
}

# The null device of the host.
set null [expr {$tcl_platform(platform) eq "windows" ? "NUL" : "/dev/null"}]
set queue $argv
set running 0
# A file with real windows starts when no other file runs, and no other
# file starts while it runs: two of them would take the focus from each
# other.
set realRunning 0
proc startNext {} {
    global queue running jobs realRunning
    while {$running < $jobs && [llength $queue] && !$realRunning} {
        set k -1
        foreach f $queue {
            incr k
            if {![isReal $f]} break
        }
        if {[isReal $f]} {
            if {$running > 0} break
            set realRunning 1
        }
        set queue [lreplace $queue $k $k]
        incr running
        runFile $f
    }
    if {$running == 0 && ![llength $queue]} {set ::finished 1}
}
set finished 0
startNext
if {!$finished} {vwait finished}

# A run that wanted real windows and had no desktop writes no record.
set fell {}
foreach f $argv {
    if {$f in $realFiles && $desktop eq "none"} {lappend fell $f}
}
if {[llength $fell]} {puts "no desktop session: [join $fell {, }] ran headless"}
# A locked session skips tests, so its counts are no record either.
if {$desktop eq "locked"} {puts "locked session: the tests of the focus and of the stacking order skipped"}
if {[llength $fell] || ($desktop eq "locked" && [llength [lmap f $argv {expr {$f in $realFiles ? $f : [continue]}}]])} {
    if {$log ne "" || $plog ne ""} {
        puts "the record (-o, -p) is not written: it holds the runs with real windows"
        set log ""
        set plog ""
    }
}
if {$log ne ""} {
    set lg [open $log w]
    # The head gives the date and the commit of the run, for
    # `tools/tksuite-bucket.tcl --pages`.
    set commit unknown
    catch {set commit [exec git -C $here rev-parse --short HEAD]}
    puts $lg "# The result of each test file of $tkname on ztk: file, total, pass,"
    puts $lg "# fail, skip, blocked, status. Made by `tools/tksuite.tcl -o` on"
    puts $lg "# [clock format [clock seconds] -format %Y-%m-%d] at commit $commit, on $::tcl_platform(os) $::tcl_platform(machine)."
    set real {}
    foreach f $argv {
        if {[info exists mode($f)] && $mode($f) eq "real"} {lappend real $f}
    }
    if {[llength $real]} {
        puts $lg "# With real windows: [join $real {, }]. The other files ran headless."
    }
}
if {$plog ne ""} {
    set pg [open $plog w]
    fconfigure $pg -translation lf
    puts $pg [join {file kind name detail} \t]
}
set tt 0; set tp 0; set tf 0; set ts 0; set tb 0
foreach f $argv {
    set n [string map {/ _} $f]
    set out [readFile [file join $work out $n.txt]]
    set rc [string trim [readFile [file join $work out $n.rc]]]
    set outLines [split $out \n]
    set p 0; set x 0; set s 0
    set end 0; set err 0
    set tests {}
    set why ""
    foreach l $outLines {
        if {[string match "tt\tpass\t*" $l]} {incr p; lappend tests $l}
        if {[string match "tt\tfail\t*" $l]} {incr x; lappend tests $l}
        if {[string match "tt\tskip\t*" $l]} {incr s; lappend tests $l}
        if {[string match "tt-error\t*" $l]} {
            if {!$err} {set why [lindex [split $l \t] 1]}
            set err 1
        }
        if {[string match "tt-end\t*" $l]} {set end 1}
    }
    set total ""
    foreach r $wishRows {
        if {[lindex $r 0] eq $f} {set total [lindex $r 1]; break}
    }
    # A file can define a test that wish skips at its definition: the
    # osVersion of ztk is 0, so winDialog-5.15 of `if {![vista?]}` is
    # there. The total then counts each test of the run.
    if {$total eq "" || $total < $p + $x + $s} {set total [expr {$p + $x + $s}]}
    set b [expr {$total - $p - $x - $s}]
    if {$b < 0} {set b 0}
    if {$rc == 124 || $rc == 137} {
        set status timeout
    } elseif {$rc != 0} {
        set status "exit $rc"
    } elseif {$err} {
        set status error
    } elseif {$end} {
        set status ok
    } else {
        set status "no end"
    }
    set how ""
    if {$f in $realFiles} {set how "  $mode($f)"}
    puts [format {%-28s total %5d pass %5d fail %4d skip %4d blocked %4d  %s%s} $f $total $p $x $s $b $status $how]
    incr tt $total; incr tp $p; incr tf $x; incr ts $s; incr tb $b
    if {$log ne ""} {puts $lg "$f\t$total\t$p\t$x\t$s\t$b\t$status"}
    if {$plog ne ""} {
        # The copy of the tests folder is TESTS, the folder of the run
        # is WORK, the program is ZTK, and the source folder is SRC, so
        # two runs give the same lines, with no local path. The program
        # is in the source folder, so it comes first.
        set map [list $ztk ZTK $root SRC $work/run/$n TESTS $work WORK]
        foreach l $tests {
            puts $pg [string map $map "$f[string range $l 2 end]"]
        }
        if {$b > 0} {
            if {$why eq ""} {set why $status}
            puts $pg "$f\tblocked\t*\t$b: [string map $map $why]"
        }
    }
}
puts [format {%-28s total %5d pass %5d fail %4d skip %4d blocked %4d} total $tt $tp $tf $ts $tb]
if {$log ne ""} {close $lg}
if {$plog ne ""} {close $pg}
cleanup
