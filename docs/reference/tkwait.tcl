# The reference of the command tkwait. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command tkwait {
    area events
    kind command
    since 1.0.0-beta.1
    synopsis {tkwait variable NAME}
    synopsis {tkwait visibility WINDOW}
    synopsis {tkwait window WINDOW}
    summary {Runs the event loop until a variable changes, a widget shows, or a widget is destroyed.}
    description {
        `tkwait` runs events, timers of `after`, and bindings until its condition is true, and then returns. The script after the call runs only then, so a dialog procedure can wait for the answer of the user and give it as its result. Each event of the application runs during the wait, also events of other windows.

        When no event can come, such as in `ztk --headless` with no timer and no input left, the wait gives the error `can't wait for KIND "NAME": would wait forever`. The subcommands accept a short form of two or more letters, such as `va` for `variable`.
    }
    returns {An empty string.}
    see {destroy bind grab}
    difference {Some errors of `tkwait` still have the `-errorcode` `NONE`, except the errors of the count of arguments. Tk 8.6.16 gives a code such as `TK LOOKUP WINDOW` or `TK WAIT PREMATURE`.}
    difference {A bad subcommand gives the error `wrong # args: should be "tkwait variable|visibility|window name"`. Tk 8.6.16 gives `bad option "WORD": must be variable, visibility, or window`, and `ambiguous option` for `v`.}
    difference {A wait that no event can end gives an error in ztk. Tk 8.6.16 waits with no end.}
    example {
        after 10 {set ::answer yes}
        tkwait variable ::answer
        set answer
    } yes
    example {
        toplevel .dlg
        after 10 {destroy .dlg}
        tkwait window .dlg
        winfo exists .dlg
    } 0
    example {
        frame .f
        pack .f
        tkwait visibility .f
        winfo ismapped .f
    } 1
    example {
        after 10 {set ::short 1}
        tkwait va ::short
    } {}
    error {tkwait} {wrong # args: should be "tkwait variable|visibility|window name"} {TCL WRONGARGS}
    error {tkwait window .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    error {
        frame .g
        after 10 {destroy .g}
        tkwait visibility .g
    } {window ".g" was deleted before its visibility changed} NONE
    error {tkwait variable ::never} {can't wait for variable "::never": would wait forever} NONE -note {No timer or event can set the variable.}
}
