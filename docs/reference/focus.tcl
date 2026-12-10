# The reference of the command focus. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command focus {
    area events
    kind command
    since 1.0.0-beta.1
    synopsis {focus}
    synopsis {focus WINDOW}
    synopsis {focus -displayof WINDOW}
    synopsis {focus -force WINDOW}
    synopsis {focus -lastfor WINDOW}
    summary {Gives or sets the widget that gets the keys of the keyboard.}
    description {
        The focus widget gets each key event of the application. With no argument, `focus` gives its name, or an empty string when no widget of the application has the focus. With WINDOW, `focus` gives the focus to WINDOW and gives an empty string. An empty WINDOW leaves the focus as it is.

        A change of the focus sends `<FocusOut>` to the old widget and `<FocusIn>` to the new one. The Tab key moves the focus to the next widget with `-takefocus`. When the focus widget is destroyed, no widget has the focus.
    }
    returns {The name of a widget, or an empty string.}
    see {destroy button}
    difference {The errors of `focus` have the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TK LOOKUP WINDOW`.}
    difference {The options need their full names in ztk. Tk 8.6.16 accepts a unique short form, such as `-l` for `-lastfor`.}
    difference {`focus -force` asks for the focus only on a shared headless display (`ZTK_HEADLESS_DISPLAY`), where it moves the focus to the app from the other apps. On another display it does not ask the platform for the focus.}
    difference {When the focus widget is destroyed, `focus` gives an empty string. Tk 8.6.16 moves the focus to the toplevel of the widget.}
    example {
        entry .e1
        entry .e2
        pack .e1 .e2
        focus .e2
        focus
    } .e2
    example {
        bind .e1 <FocusIn> {lappend ::got %W}
        focus .e1
        update
        set got
    } .e1
    example {
        focus {}
        focus
    } .e1 -note {An empty WINDOW leaves the focus as it is.}
    error {focus .nope} {bad window path name ".nope"} NONE
    error {focus a b c} {bad option "a": must be -displayof, -force, or -lastfor} NONE
    option -displayof {
        value WINDOW
        type {window name}
        summary {Gives the focus widget of the display of WINDOW.}
        description {
            ztk has one display for each application. The result is the focus widget while the platform window of the application has the focus, and an empty string while it does not.
        }
        example {
            entry .d1
            pack .d1
            focus .d1
            focus -displayof .
        } .d1
        error {focus -displayof .nope} {bad window path name ".nope"} NONE
        error {focus -displayof} {wrong # args: should be "focus -displayof window"} NONE
    }
    option -force {
        value WINDOW
        type {window name}
        summary {Gives the focus to WINDOW, also when the application does not have the focus of the platform.}
        description {
            In Tk, `-force` also asks the platform to give the focus to the application. In ztk it does so on a shared headless display, and moves the focus to the app from the other apps of it. On another display, `focus -force WINDOW` is the same as `focus WINDOW`.
        }
        example {
            entry .fo
            pack .fo
            focus -force .fo
            focus
        } .fo
        example {focus -force {}} {}
        error {focus -force .nope} {bad window path name ".nope"} NONE
    }
    option -lastfor {
        value WINDOW
        type {window name}
        summary {Gives the widget that gets the focus when the toplevel of WINDOW gets the focus.}
        description {
            The last widget that had the focus in the toplevel of WINDOW, or the toplevel when no widget in it had the focus.
        }
        example {
            entry .lf
            pack .lf
            focus .lf
            focus -lastfor .
        } .lf
        error {focus -lastfor .nope} {bad window path name ".nope"} NONE
        error {focus -bogus .} {bad option "-bogus": must be -displayof, -force, or -lastfor} NONE
    }
}
