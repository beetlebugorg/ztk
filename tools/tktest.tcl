# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A small stand-in for the tcltest package, for the test files of Tk.
# tools/tksuite.tcl runs it in ztk with the folder of the Tk tests as the
# current folder:
#
#   ztk --headless tools/tktest.tcl FILE.test
#
# It follows tools/tcltest.tcl of ztcl. It has `test` (both forms),
# `testConstraint`, `customMatch`, `cleanupTests`, and the file helpers,
# and it checks -output and -errorOutput. `loadTestedCommands` sources
# constraints.tcl of the Tk tests, as the -loadfile of tools/tk-run.tcl
# does in wish. The check of the constraints follows the three forms of
# tcltest: a Tcl expression, an expression of names, and a list of
# names.
#
# Each test prints one line as it ends, so a file that stops early keeps
# the lines of the tests that ran: `tt<TAB>kind<TAB>name<TAB>detail`.
# The kind is pass, fail, or skip. The detail of a skip is the first
# constraint that is false. The detail of a failure is `code G/W: got |
# want: result`, with G the code of the body and W the expected codes,
# or the step that failed (setup, cleanup, errorcode, output). The last
# line is `tt-end<TAB>pass<TAB>fail<TAB>skip`, or `tt-error<TAB>message`
# when the file stops with an error.

set tt_pass 0
set tt_fail 0
set tt_skip 0
proc tt_note {kind name {detail {}}} {
    global tt_pass tt_fail tt_skip
    set detail [string range [string map {\t { } \n { } \r { }} $detail] 0 299]
    catch {tt_puts stdout "tt\t$kind\t$name\t$detail"; flush stdout}
    incr tt_$kind
}

namespace eval tcltest {
    variable verbose {body error}
    variable testConstraints
    # The constraints of tcltest 2.5 on Linux. The ones of the features
    # that the runs leave out (a child process, a user) are false.
    array set testConstraints {
        unix 1 unixOnly 1 notRoot 1 tcl 1 wideIs64bit 1 longIs64bit 1
        ieeeFloatingPoint 1 eformat 1 emptyTest 0 knownBug 0
        nonPortable 0 userInteraction 0 interactive 0 singleTestInterp 0
        win 0 winOnly 0 mac 0 macOnly 0 pc 0 nt 0 root 0
        unixOrPc 1 macOrPc 0 macOrUnix 1 unixOrWin 1 macOrWin 0
        tempNotPc 1 tempNotWin 1 tempNotMac 1 tempNotUnix 0
        unixCrash 0 winCrash 1 pcCrash 1 macCrash 1
        nonBlockFiles 1 asyncPipeClose 1 stdio 1 unixExecs 0
    }
    # On Windows (`--windowingsystem win32`, the default there), the
    # constraints of tcltest 2.5 on Windows: winWm.test and the other
    # tests of the platform run.
    if {[tk windowingsystem] eq "win32"} {
        array set testConstraints {
            unix 0 unixOnly 0 win 1 winOnly 1 pc 1 nt 1
            unixOrPc 1 macOrPc 1 macOrUnix 0 unixOrWin 1 macOrWin 1
            tempNotPc 0 tempNotWin 0 tempNotMac 1 tempNotUnix 1
            unixCrash 1 winCrash 0 pcCrash 0 macCrash 1
        }
    }
    # testmetrics of the test library of Tk on Windows: the size of the
    # arrows of a classic scrollbar, a square of its width.
    if {[tk windowingsystem] eq "win32"} {
        proc ::testmetrics {what w} {
            switch -- $what {
                cyvscroll { winfo width $w }
                cxhscroll { winfo height $w }
                default { error "bad option \"$what\": must be cxhscroll or cyvscroll" }
            }
        }
    }
    variable match
    array set match {exact {string equal} glob {string match} regexp {regexp --}}
}

proc tcltest::testConstraint {name args} {
    variable testConstraints
    # fontchooser.test sets scriptImpl when ::tk::fontchooser::Configure is
    # a proc. wish on Windows has the font dialog of the system, and ztk on
    # Windows too, so the proc is not there; the headless backend of a run
    # has no font dialog and gets the dialog that ztk draws. A run with
    # win32 takes the value of wish on Windows.
    # wish on Windows has no send, so constraints.tcl and winSend.test
    # set secureserver and winSend to 0 there. ztk keeps send on Windows
    # (docs/differences.md), and its unit tests cover it; a run with win32
    # takes the values of wish, and the tests of send skip.
    if {$name in {scriptImpl secureserver winSend} && [tk windowingsystem] eq "win32" && [llength $args] > 0} {
        set args {0}
    }
    if {[llength $args] > 0} {
        set testConstraints($name) [lindex $args 0]
    }
    if {[info exists testConstraints($name)]} { return $testConstraints($name) }
    return 0
}

# The value of one named constraint. An unknown name is false.
proc tt_con {c} {
    set v [tcltest::testConstraint $c]
    return [expr {[string is boolean -strict $v] && $v}]
}

# Gives the first constraint that stops a test, or an empty string.
proc tt_blocked {constraints} {
    if {[string match {*[$\[]*} $constraints]} {
        if {[catch {uplevel #0 [list expr $constraints]} ok] || !$ok} {
            return "expr:$constraints"
        }
        return {}
    }
    if {[regexp {[^.:_a-zA-Z0-9 \n\r\t]} $constraints]} {
        regsub -all {[.\w]+} $constraints {[tt_con &]} e
        if {[catch {expr $e} ok] || !$ok} { return "expr:$constraints" }
        return {}
    }
    foreach c $constraints {
        if {![tt_con $c]} { return $c }
    }
    return {}
}

proc tcltest::customMatch {mode script} {
    set ::tcltest::match($mode) $script
}
proc tt_same {mode want got} {
    return [uplevel #0 $::tcltest::match($mode) [list $want $got]]
}

# Takes the place of `puts` while a test checks its output.
rename puts tt_puts
set tt_capture 0
proc puts {args} {
    global tt_capture tt_out tt_err
    if {!$tt_capture} { return [tt_puts {*}$args] }
    set nl \n
    if {[lindex $args 0] eq "-nonewline"} {
        set nl {}
        set args [lrange $args 1 end]
    }
    switch [llength $args] {
        1 { set ch stdout; set text [lindex $args 0] }
        2 { lassign $args ch text }
        default { error {wrong # args: should be "puts ?-nonewline? ?channelId? string"} }
    }
    switch -- $ch {
        stdout { append tt_out $text $nl }
        stderr { append tt_err $text $nl }
        default { return [tt_puts {*}$args] }
    }
    return
}

proc tcltest::test {name desc args} {
    set constraints {}
    set setup {}
    set cleanup {}
    set match exact
    set codes {ok return}
    set body {}
    set result {}
    set ecode *
    # The option form: the first argument starts with "-", or there is
    # one argument. One argument is a list of options and values. Each
    # value is then the concat of its words in the caller, as in tcltest.
    if {[string match -* [lindex $args 0]] || [llength $args] <= 1} {
        set opts $args
        if {[llength $args] == 1} {
            set opts {}
            foreach {k v} [lindex $args 0] {
                lappend opts $k [uplevel 1 [list ::concat $v]]
            }
        }
        if {[llength $opts] % 2} {
            return -code error "missing value for option \"[lindex $opts end]\""
        }
        foreach {k v} $opts {
            switch -- $k {
                -constraints { set constraints $v }
                -setup { set setup $v }
                -body { set body $v }
                -cleanup { set cleanup $v }
                -result { set result $v }
                -returnCodes { set codes $v }
                -errorCode { set ecode $v }
                -match { set match $v }
                -output { set want_out $v }
                -errorOutput { set want_err $v }
                default {
                    return -code error "bad option \"$k\": must be -body, -cleanup, -constraints, -errorCode, -errorOutput, -match, -output, -result, -returnCodes, or -setup"
                }
            }
        }
        # An -errorCode with no error in -returnCodes expects an error.
        if {$ecode ne "*" && "error" ni $codes && 1 ni $codes} { set codes 1 }
    } elseif {[llength $args] == 3} {
        lassign $args constraints body result
    } elseif {[llength $args] == 2} {
        lassign $args body result
    } else {
        return -code error {wrong # args: should be "test name desc ?options?"}
    }
    set why [tt_blocked $constraints]
    # A run with real windows in a locked session (tksuite.tcl): the
    # system gives no window the focus and keeps no stacking order.
    if {$why eq "" && [info exists ::env(ZTK_SUITE_LOCKED)] && [regexp -nocase {focus|stackorder} "$desc $body"]} {
        set why "locked session"
    }
    if {$why in {secureserver winSend} && [tk windowingsystem] eq "win32"} {
        set why "wish on Windows has no send"
    }
    if {$why ne ""} { tt_note skip $name $why; return }
    if {![info exists ::tcltest::match($match)]} { tt_note skip $name "match:$match"; return }
    set t [list setup $setup cleanup $cleanup result $result codes $codes ecode $ecode match $match]
    if {[info exists want_out]} { lappend t want_out $want_out }
    if {[info exists want_err]} { lappend t want_err $want_err }
    tailcall ::tcltest::RunTest $name $body $t
}

proc tcltest::RunTest {name script t} {
    global tt_capture tt_out tt_err
    set tt_out {}
    set tt_err {}
    set tt_capture [expr {[dict exists $t want_out] || [dict exists $t want_err]}]
    set ::tt_in_test 1
    set scode [catch {uplevel 1 [dict get $t setup]} msg sopts]
    if {$scode == 1} {
        set ::tt_in_test 0
        set tt_capture 0
        if {[dict get $sopts -errorcode] eq {TKTEST SHAREDDISPLAY}} {
            tt_note skip $name sharedDisplay
        } else {
            tt_note fail $name "setup: $msg"
        }
        catch {uplevel 1 [dict get $t cleanup]}
        return
    }
    set code [catch {uplevel 1 $script} actual opts]
    set ::tt_in_test 0
    if {$code == 1 && [dict get $opts -errorcode] eq {TKTEST SHAREDDISPLAY}} {
        set tt_capture 0
        catch {uplevel 1 [dict get $t cleanup]}
        tt_note skip $name sharedDisplay
        return
    }
    set clean_code [catch {uplevel 1 [dict get $t cleanup]} clean_msg]
    set tt_capture 0
    tt_finish $name $t $code $actual $opts $clean_code $clean_msg
}

# Compares the result of a test with the expected one, and counts it.
proc tt_finish {name t code actual opts clean_code clean_msg} {
    global tt_out tt_err
    dict with t {}
    set ecode_ok [expr {$code != 1 || [string match $ecode [dict get $opts -errorcode]]}]
    set code_ok 0
    foreach c $codes {
        set c [string map {ok 0 normal 0 error 1 return 2 break 3 continue 4} $c]
        if {$c == $code} { set code_ok 1 }
    }
    if {[catch {tt_same $match $result $actual} same]} { set same 0 }
    set out_ok 1
    if {[info exists want_out] && [catch {tt_same $match $want_out $tt_out} out_ok]} {
        set out_ok 0
    }
    set err_ok 1
    if {[info exists want_err] && [catch {tt_same $match $want_err $tt_err} err_ok]} {
        set err_ok 0
    }
    if {$code_ok && $ecode_ok && $same && $out_ok && $err_ok && $clean_code != 1} {
        tt_note pass $name
        return
    }
    if {$clean_code == 1} {
        set detail "cleanup: $clean_msg"
    } elseif {!$code_ok || !$same} {
        set want [lsort -unique [string map {ok 0 normal 0 error 1 return 2 break 3 continue 4} $codes]]
        set detail "code $code/[join $want ,]: [string range $actual 0 139] | want: [string range $result 0 139]"
    } elseif {!$ecode_ok} {
        set detail "errorcode: [dict get $opts -errorcode]"
    } else {
        set detail "output: $tt_out$tt_err"
    }
    tt_note fail $name $detail
}

proc tcltest::cleanupTests {args} {}
# The tests of Tk 9 ask for -testdir, to source main.tcl, and for
# -singleproc. The test folder is the folder of the file: the files of
# ttk/ find main.tcl in the folder above. The folder of the temporary
# files is the working folder, as in tcltest, where makeFile writes.
proc tcltest::configure {args} {
    switch -- [lindex $args 0] {
        -testdir {return [file dirname [file normalize $::tt_file]]}
        -singleproc {return 0}
        -tmpdir - -workingdir {return [pwd]}
        -tmpdir {return [pwd]}
    }
    return ""
}
proc tcltest::verbose {args} {}
proc tcltest::DebugPuts {level string} {}
# testphotostringmatch of tkTest.c of Tk 9: the match of the list
# format of photo images.
if {[package vsatisfies [info tclversion] 9-]} {
    interp alias {} testphotostringmatch {} ::ztk::priv::photostringmatch
}

# testwrapper of the Tk test binary gives the X id of the window that
# the window manager wraps around a toplevel. ztk has no wrapper window,
# so the harness gives an id of its own, and `event generate` to that id
# acts as the X server and the focus filter of Tk do for the events that
# reach a wrapper (the results of the Tk 8.6.16 test binary for
# focus-2.6 to focus-2.17):
#
# - FocusIn with the detail NotifyAncestor, NotifyVirtual,
#   NotifyNonlinear, or NotifyNonlinearVirtual gives the toplevel the
#   keyboard, and FocusOut with one of them takes it away. Another
#   detail changes nothing.
# - Enter with `-focus 1` and a detail other than NotifyInferior, while
#   the app has no keyboard, gives the keyboard to the toplevel, as the
#   implicit focus of X does. The next Leave of a wrapper with such a
#   detail takes it away from that toplevel.
#
# `ztk::inject TOP focus in|out` makes the change, with the events of a
# window that gains or loses the keyboard. Like each test command here,
# it lives in this harness, so no app of ztk has it.
array set tt_wrapper {}
set tt_implicit {}
array set tt_made {}
proc testwrapper {w} {
    # Tk makes the wrapper of a toplevel at its first map, or when wm
    # group, wm transient, or wm iconwindow names it; before that, none.
    if {[winfo toplevel $w] eq $w && ![winfo ismapped $w] && ![info exists ::tt_made([winfo id $w])]} { return "" }
    set ::tt_made([winfo id $w]) 1
    set id [format 0x%x [expr {[winfo id $w] | 0x40000000}]]
    set ::tt_wrapper($id) $w
    return $id
}
rename wm tt_wm
proc wm {args} {
    set r [uplevel 1 [list tt_wm {*}$args]]
    if {[lindex $args 0] in {group transient iconwindow} && [llength $args] == 3 && [lindex $args 2] ne ""} {
        catch {set ::tt_made([winfo id [lindex $args 2]]) 1}
    }
    return $r
}
rename event tt_event
proc event {args} {
    if {[string first [lindex $args 0] generate] != 0 || [string length [lindex $args 0]] < 1 || ![info exists ::tt_wrapper([lindex $args 1])]} {
        return [uplevel 1 [list tt_event {*}$args]]
    }
    set top $::tt_wrapper([lindex $args 1])
    set opts [dict merge {-detail NotifyAncestor -focus 0} [lrange $args 3 end]]
    set moves [expr {[dict get $opts -detail] in {NotifyAncestor NotifyVirtual NotifyNonlinear NotifyNonlinearVirtual}}]
    switch -glob -- [lindex $args 2] {
        <FocusIn> { if {$moves} { ztk::inject $top focus in } }
        <FocusOut> { if {$moves} { ztk::inject $top focus out } }
        <Enter> {
            # The loss of the keyboard to a second app (focusClear) comes
            # as an event of the shared display.
            update
            if {[dict get $opts -focus] && [dict get $opts -detail] ne "NotifyInferior" && [focus] eq ""} {
                set ::tt_implicit $top
                ztk::inject $top focus in
            }
        }
        <Leave> {
            if {$::tt_implicit ne "" && [dict get $opts -detail] ne "NotifyInferior"} {
                set top $::tt_implicit
                set ::tt_implicit {}
                ztk::inject $top focus out
            }
        }
    }
    return
}

# testprop of the Tk test binary reads a property of an X window: a
# string as its text, with each NUL as a newline, and a list of 32-bit
# values as hex words. ztk keeps no X properties, so the command builds
# the properties of the window manager that the tests read from the state
# of `wm`, in the layout of the ICCCM (WM_HINTS, WM_NORMAL_HINTS).
proc testprop {id prop} {
    if {![info exists ::tt_wrapper($id)]} { return "" }
    set w $::tt_wrapper($id)
    set hex {apply {{args} { join [lmap v $args {format 0x%x $v}] " " }}}
    switch -- $prop {
        WM_NAME { return [wm title $w] }
        WM_ICON_NAME { return [wm iconname $w] }
        WM_CLIENT_MACHINE { return [wm client $w] }
        WM_COMMAND {
            set c [wm command $w]
            return [expr {[llength $c] ? "[join $c \n]\n" : ""}]
        }
        WM_TRANSIENT_FOR {
            set m [wm transient $w]
            return [expr {$m eq "" ? "" : [testwrapper $m]}]
        }
        WM_PROTOCOLS {
            return [{*}$hex {*}[lmap p [concat WM_DELETE_WINDOW [lsort [wm protocol $w]]] {winfo atom $p}]]
        }
        WM_HINTS {
            set flags 0x3
            set state [dict get {normal 1 zoomed 1 iconic 3 icon 3 withdrawn 0} [wm state $w]]
            set pixmap 0; set iconw 0; set ix 0; set iy 0; set mask 0; set group 0
            if {[wm iconbitmap $w] ne ""} { set flags [expr {$flags | 0x4}]; set pixmap 1 }
            if {[wm iconwindow $w] ne ""} { set flags [expr {$flags | 0x8}]; catch {set iconw [testwrapper [wm iconwindow $w]]} }
            if {[wm iconposition $w] ne ""} { set flags [expr {$flags | 0x10}]; lassign [wm iconposition $w] ix iy }
            if {[wm iconmask $w] ne ""} { set flags [expr {$flags | 0x20}]; set mask 1 }
            if {[wm group $w] ne ""} { set flags [expr {$flags | 0x40}]; catch {set group [testwrapper [wm group $w]]} }
            return [{*}$hex $flags 1 $state $pixmap $iconw $ix $iy $mask $group]
        }
        WM_NORMAL_HINTS {
            set flags 0x50
            switch -- [wm positionfrom $w] { user { set flags [expr {$flags | 0x1}] } program { set flags [expr {$flags | 0x4}] } }
            switch -- [wm sizefrom $w] { user { set flags [expr {$flags | 0x2}] } program { set flags [expr {$flags | 0x8}] } }
            lassign [wm minsize $w] minw minh
            lassign [wm maxsize $w] maxw maxh
            lassign [wm resizable $w] rx ry
            if {!$rx} { set minw [winfo width $w]; set maxw $minw }
            if {!$ry} { set minh [winfo height $w]; set maxh $minh }
            set maxw [expr {max($maxw, $minw)}]
            set maxh [expr {max($maxh, $minh)}]
            set flags [expr {$flags | 0x20}]
            # With a grid, the sizes count in units of the grid from a
            # base size: the requested size less the base grid.
            set incw 1; set inch 1; set basew 0; set baseh 0
            set grid [wm grid $w]
            if {$grid ne ""} {
                lassign $grid bw bh incw inch
                set basew [expr {[winfo reqwidth $w] - $bw * $incw}]
                set baseh [expr {[winfo reqheight $w] - $bh * $inch}]
                foreach v {minw maxw} { set $v [expr {$basew + [set $v] * $incw}] }
                foreach v {minh maxh} { set $v [expr {$baseh + [set $v] * $inch}] }
                set flags [expr {$flags | 0x100}]
            }
            set aspect [wm aspect $w]
            if {$aspect eq ""} { set aspect {0 0 0 0} } else { set flags [expr {$flags | 0x80}] }
            return [{*}$hex $flags 0 0 0 0 $minw $minh $maxw $maxh $incw $inch {*}$aspect $basew $baseh 0]
        }
    }
    return ""
}

# testmakeexist of the Tk test binary makes the X window of each widget
# before its first map. A widget of ztk has no window of its own, so
# there is nothing to make; the command checks each name, as
# Tk_NameToWindow does, and gives an empty result.
proc testmakeexist {args} {
    foreach w $args { winfo id $w }
    return
}

# testobjconfig of tkTest.c: the option tables of config.test.
interp alias {} testobjconfig {} ::ztk::priv::testobjconfig

# testtext of the Tk test binary, with the subcommands that the tests
# call: byteindex LINE BYTE, forwbytes INDEX COUNT, and backbytes INDEX
# COUNT. Each one sets the insert mark to the index and gives
# "LINE.CHAR BYTE", BYTE the offset in its line. A line before the first
# gives 1.0, a line past the last gives the line of `end`, a byte past
# the end of a line gives its end, and a byte inside a character gives
# the next character (textIndex.test). A move of bytes counts the
# newline as one byte, and stops at 1.0 and at the line of `end`.
proc tt_lineBytes {w line} {
    string length [encoding convertto utf-8 [$w get $line.0 "$line.0 lineend"]]
}
proc tt_textAt {w line byte} {
    set text [$w get $line.0 "$line.0 lineend"]
    set b 0
    set c 0
    foreach ch [split $text {}] {
        if {$b >= $byte} break
        incr b [string length [encoding convertto utf-8 $ch]]
        incr c
    }
    $w mark set insert $line.$c
    return [list $line.$c $b]
}
proc testtext {w cmd args} {
    set end [lindex [split [$w index end] .] 0]
    switch -- $cmd {
        byteindex {
            lassign $args line byte
            if {$line < 1} { set line 1; set byte 0 }
            if {$line >= $end} { $w mark set insert $end.0; return [list $end.0 0] }
            if {$byte < 0} { set byte 0 }
            set len [tt_lineBytes $w $line]
            if {$byte > $len} { set byte $len }
            return [tt_textAt $w $line $byte]
        }
        forwbytes - backbytes {
            lassign $args index count
            if {$cmd eq "backbytes"} { set count [expr {-$count}] }
            lassign [split [$w index $index] .] line ch
            set byte [string length [encoding convertto utf-8 [$w get $line.0 $line.$ch]]]
            incr byte $count
            while {$byte < 0} {
                incr line -1
                if {$line < 1} { $w mark set insert 1.0; return {1.0 0} }
                incr byte [expr {[tt_lineBytes $w $line] + 1}]
            }
            while {$line < $end && $byte > [set len [tt_lineBytes $w $line]]} {
                incr byte [expr {-$len - 1}]
                incr line
            }
            if {$line >= $end} { $w mark set insert $end.0; return [list $end.0 0] }
            return [tt_textAt $w $line $byte]
        }
        default { error "bad option \"$cmd\": must be byteindex, forwbytes, or backbytes" }
    }
}

# testpixel of tkTest.c of Tk 9.1: the color of the pixel at X Y of
# the window W as it shows on the screen, as #rrggbb.
proc testpixel {w x y} {
    set p [image create photo -data [ztk::snapshot $w]]
    try {
        return [format #%02x%02x%02x {*}[$p get $x $y]]
    } finally {
        image delete $p
    }
}

# constraints.tcl starts a second wish through a pipeline to test the
# display (`setupbg`). With no program for it, that step runs in a
# catch, and a test that calls `setupbg` fails.
# The image types test and oldtest of the test commands of Tk. The test
# files of Tk 9.1 do not call loadTestedCommands.
catch {::ztk::priv::testimages on}

proc tcltest::loadTestedCommands {args} {
    set f [open [file join [pwd] constraints.tcl]]
    set text [read $f]
    close $f
    set bg "setupbg\nset app \[dobg {tk appname}\]"
    if {[string first $bg $text] >= 0} {
        set text [string map [list $bg "catch {$bg}"] $text]
    }
    uplevel #0 $text
    # The second app needs the shared headless display, which ztk has on
    # Linux and macOS (ZTK_HEADLESS_DISPLAY). Elsewhere, as Tk gives each
    # platform its constraints, the constraint sharedDisplay is false, and
    # a test that starts a second app with setupbg or dobg is a skip. A
    # setupbg outside a test, at the top of focus.test, does nothing.
    # tcl_platform(os) of ztcl does not name the host, so the check
    # asks ztk whether it has the display.
    tcltest::testConstraint sharedDisplay [expr {![catch {::ztk::priv::display on} on] && $on}]
    if {![tcltest::testConstraint sharedDisplay]} {
        proc ::setupbg args {
            if {!$::tt_in_test} return
            return -code error -errorcode {TKTEST SHAREDDISPLAY} "a second app needs the shared headless display of Linux or macOS"
        }
        proc ::dobg args {
            return -code error -errorcode {TKTEST SHAREDDISPLAY} "a second app needs the shared headless display of Linux or macOS"
        }
        proc ::cleanupbg args {}
        # The tests of send need the registry of the shared display, as
        # they need X in Tk (notAqua).
        tcltest::testConstraint secureserver 0
    }
}
set tt_in_test 0
# The interpreter of a child process: the program of tksuite.tcl, ztk
# with the flags of the run on the same headless display. The constraint
# stdio is true: the child reads its commands on a pipe, as wish does.
proc tcltest::interpreter {args} {
    if {[info exists ::env(ZTK_TEST_INTERPRETER)]} {return $::env(ZTK_TEST_INTERPRETER)}
    return [info nameofexecutable]
}
proc tcltest::temporaryDirectory {args} { return [pwd] }
proc tcltest::testsDirectory {args} { return [pwd] }
proc tcltest::workingDirectory {args} { return [pwd] }
proc tcltest::makeFile {contents name {dir {}}} {
    if {$dir eq ""} { set dir [pwd] }
    set path [file join $dir $name]
    set f [open $path w]
    fconfigure $f -translation lf
    if {[string index $contents end] ne "\n"} { append contents \n }
    tt_puts -nonewline $f $contents
    close $f
    return $path
}
proc tcltest::removeFile {name {dir {}}} {
    if {$dir eq ""} { set dir [pwd] }
    file delete -force [file join $dir $name]
}
proc tcltest::makeDirectory {name {dir {}}} {
    if {$dir eq ""} { set dir [pwd] }
    set path [file join $dir $name]
    file mkdir $path
    return $path
}
proc tcltest::removeDirectory {name {dir {}}} {
    if {$dir eq ""} { set dir [pwd] }
    file delete -force [file join $dir $name]
}
proc tcltest::viewFile {name {dir {}}} {
    if {$dir eq ""} { set dir [pwd] }
    set f [open [file join $dir $name]]
    set text [read -nonewline $f]
    close $f
    return $text
}
namespace eval tcltest {namespace export *}
package provide tcltest 2.5.9

# The classic theme has the sizes and the colors of Tk on X11.
ztk::style theme classic

# The test file runs at the global level, with no arguments, as in wish.
set tt_file [lindex $argv 0]
set argv {}
set argc 0
if {[catch {uplevel #0 [list source $tt_file]} msg]} {
    tt_puts stdout "tt-error\t[string range [string map {\t { } \n { }} $msg] 0 299]"
}
tt_puts stdout "tt-end\t$tt_pass\t$tt_fail\t$tt_skip"
flush stdout
exit 0
