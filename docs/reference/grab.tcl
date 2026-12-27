# The reference of the command grab. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command grab {
    area events
    kind command
    since 1.0.0-beta.1
    synopsis {grab ?-global? WINDOW}
    synopsis {grab SUBCOMMAND ?ARG ...?}
    summary {Keeps the pointer events of the application in one widget and its descendants.}
    description {
        While a widget has the grab, a pointer event over a widget outside its tree goes to the grab widget. A dialog uses a grab so that a click on the main window does not reach the widgets of the main window. The application has at most one grab, and a new grab replaces the old one. The grab ends when its widget is destroyed.

        `grab WINDOW` is the same as `grab set WINDOW`. ztk has local grabs only. `-global` is accepted and gives a local grab, because a program cannot take the pointer of other programs on Wayland. `grab status` gives `global` for such a grab. `event generate` is not affected by a grab.
    }
    see {{grab set} {grab release} {grab current} focus}
    difference {Some errors of `grab` still have the `-errorcode` `NONE`, except the errors of the count of arguments of a subcommand. Tk 8.6.16 gives a code such as `TK LOOKUP WINDOW`.}
    difference {A global grab is a local grab in ztk: pointer events of other programs stay with those programs.}
    difference {A widget that is not on the screen can get the grab in ztk. Tk 8.6.16 gives the error `grab failed: window not viewable`.}
    difference {`grab current` with the name of a widget that does not exist gives an empty list while no widget has the grab. Tk 8.6.16 gives the error `bad window path name`.}
    difference {The subcommands and `-global` need their full names. Tk 8.6.16 accepts a unique short form, such as `-g` for `-global`.}
    example {
        frame .dlg -width 20 -height 20
        frame .main -width 20 -height 20
        pack .dlg .main
        update
        bind .dlg <1> {lappend ::got dlg}
        bind .main <1> {lappend ::got main}
        grab .dlg
        set ::got {}
        ztk::inject . press 1 5 25
        ztk::inject . release 1 5 25
        update
        set got
    } dlg -note {The click is over `.main`, and it goes to the grab widget `.dlg`.}
    example {
        grab release .dlg
        set ::got {}
        ztk::inject . press 1 5 25
        ztk::inject . release 1 5 25
        update
        set got
    } main
    error {grab} {wrong # args: should be "grab ?-global? window" or "grab option ?arg ...?"} {TCL WRONGARGS}
    error {grab bogus} {bad option "bogus": must be current, release, set, or status} {TCL LOOKUP INDEX option bogus}
    error {grab .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}

    subcommand set {
        synopsis {grab set ?-global? WINDOW}
        summary {Gives the grab to a widget.}
        description {
            WINDOW gets the grab, and the old grab ends. A second call on the grab widget changes only the status between local and global.
        }
        returns {An empty string.}
        see {{grab release} {grab status}}
        example {
            frame .s
            grab set .s
            grab current
        } .s
        example {
            .s configure -width 40 -height 40
            pack .s
            update
            grab set -global .s
            grab status .s
        } global
        error {grab set} {wrong # args: should be "grab set ?-global? window"} {TCL WRONGARGS}
        error {grab set .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        option -global {
            type {flag}
            summary {Sets a global grab in place of a local grab.}
        }
    }

    subcommand release {
        synopsis {grab release WINDOW}
        summary {Ends the grab of a widget.}
        description {
            When WINDOW has the grab, the grab ends. When it does not, the call has no effect.
        }
        returns {An empty string.}
        see {{grab set}}
        example {
            frame .r
            grab .r
            grab release .r
            list [grab current] [grab status .r]
        } {{} none}
        example {
            frame .r2
            grab release .r2
        } {}
        error {grab release} {wrong # args: should be "grab release window"} {TCL WRONGARGS}
    }

    subcommand current {
        synopsis {grab current ?WINDOW?}
        summary {Gives the widget with the grab.}
        description {
            Gives the grab widget as a list of one name, or an empty list when no widget has the grab. ztk has one display, so a WINDOW gives the same result. A WINDOW that does not exist is an error.
        }
        returns {A list of zero or one widget name.}
        see {{grab status}}
        example {
            frame .c
            grab .c
            list [grab current] [grab current .]
        } {.c .c}
        example {
            destroy .c
            grab current
        } {} -note {The grab ends with its widget.}
        error {grab current a b} {wrong # args: should be "grab current ?window?"} {TCL WRONGARGS}
    }

    subcommand status {
        synopsis {grab status WINDOW}
        summary {Gives the grab status of a widget: none, local, or global.}
        description {
            `none` is a widget with no grab. `local` and `global` give the kind of grab that the script asked for.
        }
        returns {`none`, `local`, or `global`.}
        see {{grab current}}
        example {
            frame .st
            set a [grab status .st]
            grab .st
            list $a [grab status .st]
        } {none local}
        error {grab status} {wrong # args: should be "grab status window"} {TCL WRONGARGS}
    }
}
