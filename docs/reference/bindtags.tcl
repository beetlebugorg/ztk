# The reference of the command bindtags. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command bindtags {
    area events
    kind command
    since 1.0.0-beta.1
    synopsis {bindtags WINDOW ?TAGLIST?}
    summary {Gives or sets the list of binding tags of a widget, in the order that its events use them.}
    description {
        An event of a widget runs the bindings of each tag of its list, from the first tag to the last. `break` in a binding script stops the later tags. With no TAGLIST, `bindtags` gives the list.

        The default list has four tags: the widget, its class, its toplevel, and `all`. A toplevel has three, because it is its own toplevel. The class of `.` is the name of the application with a capital first letter, such as `App.tcl` for a script `app.tcl`.

        TAGLIST replaces the list. A tag can be any word, so a script can give a group of widgets the bindings of one tag. An empty TAGLIST sets the default list again.
    }
    returns {The list of tags, or an empty string when TAGLIST is given.}
    see {bind button}
    difference {Some errors of `bindtags` still have the `-errorcode` `NONE`, except the errors of the count of arguments and of the list. Tk 8.6.16 gives `TK LOOKUP WINDOW` for a name that is not a widget.}
    example {
        button .b
        bindtags .b
    } {.b Button . all}
    example {
        toplevel .t
        bindtags .t
    } {.t Toplevel all}
    example {
        bindtags .b {Shortcut .b}
        bindtags .b
    } {Shortcut .b}
    example {
        bindtags .b {}
        bindtags .b
    } {.b Button . all} -note {An empty list sets the default list again.}
    example {
        frame .h -width 10 -height 10
        pack .h
        update
        bindtags .h {Special .h}
        bind Special <1> {lappend ::order special}
        bind .h <1> {lappend ::order widget}
        set ::order {}
        event generate .h <1>
        set order
    } {special widget} -note {The tag Special is first in the list, so its binding runs first.}
    error {bindtags} {wrong # args: should be "bindtags window ?taglist?"} {TCL WRONGARGS}
    error {bindtags .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    error {bindtags .b "a \{"} {unmatched open brace in list} {TCL VALUE LIST BRACE}
}
