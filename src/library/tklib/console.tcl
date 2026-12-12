# The console of ztk: the file console.tcl of `tk_library` (ztk#1063).
# A host makes the console as wish does: a new interp with Tk, the
# command `consoleinterp` in it (`eval` and `record` run a script in the
# main interp), and then `source [file join $tk_library console.tcl]` in
# it. This file is the code of ztk, with the entry points of the console
# of Tk: tk::ConsoleInit, tk::ConsolePrompt, tk::ConsoleInvoke,
# tk::ConsoleOutput, tk::ConsoleExit, and tk::ConsoleAbout. The window
# is "." of the console interp: a text .console with a scrollbar. Each
# line after the prompt goes to the main interp when it is a complete
# command; Up and Down walk the commands typed before.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::tk::console {
    # The lines of a command that is not complete yet.
    variable buffer ""
    # The commands typed, and the place of Up and Down in them.
    variable history {}
    variable at 0
}

proc ::tk::ConsoleInit {} {
    # A console of a script starts hidden; `console show` shows it.
    if {[catch {consoleinterp eval {set ::tcl_interactive}} on] || !$on} {
        wm withdraw .
    }
    wm title . Console
    text .console -wrap char -yscrollcommand {.sb set} -font TkFixedFont -width 80 -height 24
    scrollbar .sb -command {.console yview}
    pack .sb -side right -fill y
    pack .console -side left -fill both -expand 1
    .console tag configure stderr -foreground #b42318
    .console tag configure stdout -foreground #1c4f9c
    .console tag configure prompt -foreground #585b61
    ::tk::ConsoleBind .console
    ::tk::ConsolePrompt
    focus .console
}

# The prompt at the end: % for a new command, > for the next line of one.
proc ::tk::ConsolePrompt {{partial normal}} {
    set w .console
    set text [expr {$partial eq "normal" ? "% " : "> "}]
    $w insert end $text prompt
    $w mark set promptEnd end-1c
    $w mark gravity promptEnd left
    # Output goes in before the prompt, in order.
    $w mark set output "promptEnd - [string length $text] chars"
    $w mark gravity output right
    $w mark set insert end
    $w see end
}

# Return: the line after the prompt goes to the main interp when the
# lines so far make a complete command.
proc ::tk::ConsoleInvoke {args} {
    variable ::tk::console::buffer
    variable ::tk::console::history
    variable ::tk::console::at
    set w .console
    set line [$w get promptEnd end-1c]
    $w insert end \n
    append buffer $line \n
    if {![info complete $buffer]} {
        ::tk::ConsolePrompt partial
        return
    }
    set cmd [string trimright $buffer \n]
    set buffer ""
    if {[string trim $cmd] ne ""} {
        lappend history $cmd
    }
    set at [llength $history]
    set code [catch {consoleinterp record $cmd} result]
    if {$result ne ""} {
        $w insert end $result\n [expr {$code ? "stderr" : ""}]
    }
    ::tk::ConsolePrompt
}

# Up and Down: a command typed before, in place of the line.
proc ::tk::console::Walk {step} {
    variable history
    variable at
    set n [expr {$at + $step}]
    if {$n < 0 || $n > [llength $history]} return
    set at $n
    .console delete promptEnd end-1c
    .console insert promptEnd [lindex $history $at]
    .console mark set insert end-1c
    .console see end
}

proc ::tk::ConsoleBind {w} {
    bind $w <Return> {::tk::ConsoleInvoke; break}
    bind $w <KP_Enter> {::tk::ConsoleInvoke; break}
    bind $w <Up> {::tk::console::Walk -1; break}
    bind $w <Down> {::tk::console::Walk 1; break}
    # The text before the prompt does not change: a key there goes to the
    # end, and BackSpace stops at the prompt.
    bind $w <BackSpace> {
        if {[%W compare insert <= promptEnd] && [%W tag nextrange sel 1.0] eq ""} break
    }
    bind $w <KeyPress> {
        if {"%A" ne "" && [%W compare insert < promptEnd]} {%W mark set insert end-1c}
    }
}

# Output of the main interp: `puts` to stdout or stderr, before the prompt.
proc ::tk::ConsoleOutput {dest string} {
    set w .console
    $w insert output $string $dest
    $w see end
}

proc ::tk::ConsoleExit {} {
    exit
}

proc ::tk::ConsoleAbout {} {
    tk_messageBox -type ok -title "About the console" -message "The console of ztk, with Tk $::tk_patchLevel."
}

::tk::ConsoleInit
