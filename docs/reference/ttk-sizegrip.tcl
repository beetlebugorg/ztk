# The widget reference: ttk::sizegrip. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::sizegrip {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::sizegrip PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed size grip: a handle in the corner of a window that the user drags to resize the window.}
    description {
        Makes a themed size grip with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The grip draws three rows of dots. A drag of the grip changes the width and the height of its toplevel with `wm geometry`.

        Put the grip in the bottom right corner of the toplevel, such as with `grid -sticky se` in the last row and column. The grip asks for 16 by 16 logical pixels, and its default cursor is `bottom_right_corner`.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the grip is `TSizegrip`, the name of its style.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    see {ttk::frame ttk::separator {ttk::sizegrip configure}}
    example {
        wm geometry . 300x200
        ttk::sizegrip .grip
        pack .grip -side right -anchor se
        update
        event generate .grip <Button-1> -x 2 -y 2 -rootx 100 -rooty 100
        event generate .grip <B1-Motion> -x 22 -y 12 -rootx 120 -rooty 110
        event generate .grip <ButtonRelease-1>
        update
        list [winfo width .] [winfo height .]
    } {320 210}
    example {winfo class [ttk::sizegrip .corner]} TSizegrip
    error {ttk::sizegrip .x -orient vertical} {unknown option "-orient"} {TK LOOKUP OPTION -orient}
    error {
        ttk::sizegrip .twice
        ttk::sizegrip .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::sizegrip .no.s} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::sizegrip} {wrong # args: should be "ttk::sizegrip pathName ?-option value ...?"} {TCL WRONGARGS}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TSizegrip`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::sizegrip .tsgcl -class Fancy
            winfo class .tsgcl
        } Fancy
        example {
            ttk::sizegrip .tsgcl3
            winfo class .tsgcl3
        } TSizegrip
        error {
            ttk::sizegrip .tsgcl2
            .tsgcl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the widget.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. An empty value uses the cursor of the parent.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::sizegrip .tsgcu -cursor hand2
            .tsgcu cget -cursor
        } hand2
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TSizegrip` or a style of the script such as `Accent.TSizegrip`.}
        description {
            An empty value uses the style `TSizegrip`. A style name of the script ends with the name of the base style, such as `Accent.TSizegrip`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TSizegrip -foreground white
            ttk::sizegrip .tsgsy -style Accent.TSizegrip
            .tsgsy cget -style
        } Accent.TSizegrip
    }
    option -takefocus {
        value VALUE
        type {boolean, empty, or script}
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the widget.}
        description {
            `1` puts the widget in the order of the Tab key, and `0` leaves it out. The default empty value uses the default rule of Tk, and this widget is not in the order of the Tab key with it. A script runs with the path of the widget appended, and its result is the answer.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::sizegrip .tsgtf -takefocus 1
            .tsgtf cget -takefocus
        } 1
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::sizegrip instate}}
        example {
            ttk::sizegrip .tsgsx
            .tsgsx state {disabled}
        } !disabled
        example {
            ttk::sizegrip .tsgsx2
            .tsgsx2 state {disabled invalid}
            .tsgsx2 instate {disabled invalid}
        } 1
        example {
            ttk::sizegrip .tsgsx3
            set undo [.tsgsx3 state readonly]
            .tsgsx3 state $undo
            .tsgsx3 instate readonly
        } 0
        error {ttk::sizegrip .tsgsx4; .tsgsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::sizegrip .tsgsx5; .tsgsx5 state a b} {wrong # args: should be ".tsgsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::sizegrip state}}
        example {
            ttk::sizegrip .tsgis
            .tsgis state disabled
            list [.tsgis instate disabled] [.tsgis instate !disabled]
        } {1 0}
        example {
            ttk::sizegrip .tsgis2
            .tsgis2 instate !disabled {list ok}
        } ok
        error {ttk::sizegrip .tsgis3; .tsgis3 instate} {wrong # args: should be ".tsgis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::sizegrip .tsgis4; .tsgis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `sizegrip`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::sizegrip state}}
        example {
            ttk::sizegrip .tsgid
            .tsgid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::sizegrip .tsgid2; .tsgid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::sizegrip .tsgid3; .tsgid3 identify 1} {wrong # args: should be ".tsgid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::sizegrip configure}}
        example {
            ttk::sizegrip .tsgcg -cursor hand2
            .tsgcg cget -cursor
        } hand2
        error {ttk::sizegrip .tsgcg3; .tsgcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::sizegrip .tsgcg4; .tsgcg4 cget} {wrong # args: should be ".tsgcg4 cget option"} {TCL WRONGARGS}
    }
    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the widget.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{ttk::sizegrip cget}}
        example {
            ttk::sizegrip .tsgcf -cursor hand2
            .tsgcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::sizegrip .tsgcf3
            llength [.tsgcf3 configure]
        } 4
        error {ttk::sizegrip .tsgcf4; .tsgcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::sizegrip .tsgcf5; .tsgcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
