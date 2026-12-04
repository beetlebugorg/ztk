# The console of ztk: the `console` command of the main interp, as in Tk
# on Windows and macOS, and `consoleinterp`, after console.n of Tk 8.6.
#
# Tk runs its console in a second interp with its own windows. ztk has
# one interp with windows, so the console interp is the main interp: the
# window is the toplevel .console, and `console eval` and
# `consoleinterp eval` both evaluate at the global level. The window is
# made at the first `console show` or `console eval`.
#
# The screen is a ztk::terminal that runs the shell of ztcl in the main
# interp, with its colors, completion, history, and help. With no
# terminal widget in the build, the screen is a text widget and an entry.
# From then on, `puts stdout` and `puts stderr` also write to the
# console: the output of the interp through ::ztk::priv::console_tee
# (console.zig), and the real standard channels of a program with them
# through a transform of `chan push`. stderr is red.
#
# The file has no code of Tk. A script can source it again from
# [file join $tk_library console.tcl]; it only defines procs.
#
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::tk::console {
    # The screen widget, or "" before ConsoleInit.
    variable screen ""
    # 1 when the screen is a ztk::terminal.
    variable term 0
    # The channels with the transform.
    variable pushed {}
    # The title of the window.
    variable title ""
}

# Makes the console window, withdrawn, and starts the copy of stdout and
# stderr. A second call does nothing.
proc ::tk::ConsoleInit {} {
    variable ::tk::console::screen
    variable ::tk::console::term
    if {$screen ne "" && [winfo exists $screen]} return
    if {[winfo exists .console]} {destroy .console}
    toplevel .console -class Console
    wm withdraw .console
    if {$::tk::console::title eq ""} {
        set ::tk::console::title "[tk appname] Console"
    }
    wm title .console $::tk::console::title
    wm protocol .console WM_DELETE_WINDOW {console hide}
    if {[llength [info commands ::ztk::terminal]]} {
        set term 1
        set screen .console.term
        ztk::terminal $screen -shell 1 -width 80 -height 24
        pack $screen -fill both -expand 1
    } else {
        set term 0
        set screen .console.text
        text $screen -width 80 -height 24 -wrap char
        $screen tag configure stderr -foreground red
        $screen tag configure prompt -foreground blue
        entry .console.entry
        bind .console.entry <Return> {::tk::console::Invoke}
        pack .console.entry -side bottom -fill x
        pack $screen -fill both -expand 1
        set screen .console.text
    }
    # A binding of the toplevel .console, such as
    # `console eval {bind .console <Map> ...}`, runs for the toplevel
    # only, as the binding of the text widget .console of Tk does.
    set tags [bindtags $screen]
    bindtags $screen [lsearch -all -inline -not -exact $tags .console]
    focus $screen
    ::ztk::priv::console_tee
    foreach chan {stdout stderr} {
        if {$chan in $::tk::console::pushed} continue
        if {![catch {chan push $chan [list ::tk::console::Copy $chan]}]} {
            lappend ::tk::console::pushed $chan
        }
    }
    return
}

# The transform of `chan push`: gives each write to the console and
# passes the bytes on unchanged.
proc ::tk::console::Copy {chan cmd handle args} {
    switch -- $cmd {
        initialize {return {initialize finalize write}}
        write {
            set data [lindex $args 0]
            catch {::tk::ConsoleOutput $chan [encoding convertfrom utf-8 $data]}
            return $data
        }
    }
    return
}

# Writes `string` to the console. `chan` is stdout or stderr.
proc ::tk::ConsoleOutput {chan string} {
    variable ::tk::console::screen
    variable ::tk::console::term
    if {$screen eq "" || ![winfo exists $screen]} return
    if {$term} {
        set end [expr {[string index $string end] eq "\n" ? "\r\n" : ""}]
        if {$end ne ""} {set string [string range $string 0 end-1]}
        set s [string map [list \n \r\n] $string]
        if {$chan eq "stderr"} {set s "\x1b\[31m$s\x1b\[0m"}
        append s $end
        $screen write $s
    } else {
        $screen insert end $string [expr {$chan eq "stderr" ? "stderr" : ""}]
        $screen see end
    }
    return
}

# The entry of a console with no terminal: evaluates its line.
proc ::tk::console::Invoke {} {
    variable screen
    set cmd [.console.entry get]
    .console.entry delete 0 end
    $screen insert end "% $cmd\n" prompt
    set code [catch {uplevel #0 $cmd} res]
    if {$res ne ""} {
        $screen insert end "$res\n" [expr {$code == 1 ? "stderr" : ""}]
    }
    $screen see end
}

# console show|hide|title ?string?|eval script
proc ::console {args} {
    if {[llength $args] < 1} {
        return -code error -errorcode {TCL WRONGARGS} \
            "wrong # args: should be \"console option ?arg?\""
    }
    set sub [lindex $args 0]
    set subs {eval hide show title}
    if {[catch {tcl::prefix match -message option $subs $sub} sub opts]} {
        return -options $opts $sub
    }
    # Only show and eval make the window: an app such as tkcon calls
    # `console hide` at its start.
    set made [expr {$::tk::console::screen ne "" && [winfo exists .console]}]
    switch -- $sub {
        eval {
            if {[llength $args] != 2} {
                return -code error -errorcode {TCL WRONGARGS} \
                    "wrong # args: should be \"console eval command\""
            }
            ::tk::ConsoleInit
            return [uplevel #0 [lindex $args 1]]
        }
        hide - show {
            if {[llength $args] != 1} {
                return -code error -errorcode {TCL WRONGARGS} \
                    "wrong # args: should be \"console $sub\""
            }
            if {$sub eq "show"} {
                ::tk::ConsoleInit
                wm deiconify .console
                raise .console
                focus $::tk::console::screen
            } elseif {$made} {
                wm withdraw .console
            }
            return
        }
        title {
            if {[llength $args] > 2} {
                return -code error -errorcode {TCL WRONGARGS} \
                    "wrong # args: should be \"console title ?title?\""
            }
            if {[llength $args] == 2} {
                set ::tk::console::title [lindex $args 1]
                if {$made} {wm title .console $::tk::console::title}
                return
            }
            if {$made} {return [wm title .console]}
            return $::tk::console::title
        }
    }
}

# consoleinterp eval|record script: in the console interp of Tk, evaluates
# the script in the main interp; record also adds it to the history. The
# two are one interp in ztk, and ztcl keeps the history in the shell.
proc ::consoleinterp {args} {
    if {[llength $args] != 2} {
        return -code error -errorcode {TCL WRONGARGS} \
            "wrong # args: should be \"consoleinterp eval|record script\""
    }
    set sub [lindex $args 0]
    if {[catch {tcl::prefix match -message option {eval record} $sub} sub opts]} {
        return -options $opts $sub
    }
    return [uplevel #0 [lindex $args 1]]
}
