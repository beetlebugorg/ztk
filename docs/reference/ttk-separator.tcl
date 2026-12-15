# The widget reference: ttk::separator. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::separator {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::separator PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed separator: a thin line between groups of widgets.}
    description {
        Makes a themed separator with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A separator is a horizontal or a vertical line. It asks for a size of 1 logical pixel, so give it its length with the geometry manager, such as `pack -fill x` or `grid -sticky ew`.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the separator is `TSeparator`, the name of its style.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    difference {A separator asks for 1 pixel in each direction. In Tk 8.6.16 it asks for 2 pixels.}
    see {ttk::frame ttk::label {ttk::separator configure}}
    example {
        ttk::separator .line
        pack .line -fill x -pady 4
        update
        winfo height .line
    } 1
    example {winfo class [ttk::separator .rule -orient vertical]} TSeparator
    error {ttk::separator .x -length 10} {unknown option "-length"} {TK LOOKUP OPTION -length} -note {The geometry manager sets the length of a separator.}
    error {
        ttk::separator .twice
        ttk::separator .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::separator .no.s} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::separator} {wrong # args: should be "ttk::separator pathName ?-option value ...?"} {TCL WRONGARGS}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TSeparator`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::separator .tspcl -class Fancy
            winfo class .tspcl
        } Fancy
        example {
            ttk::separator .tspcl3
            winfo class .tspcl3
        } TSeparator
        error {
            ttk::separator .tspcl2
            .tspcl2 configure -class Other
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
            ttk::separator .tspcu -cursor hand2
            .tspcu cget -cursor
        } hand2
    }
    option -orient {
        look {horizontal vertical}
        value ORIENT
        type orientation
        default horizontal
        dbname orient
        dbclass Orient
        summary {The direction of the line: `horizontal` or `vertical`.}
        description {A horizontal separator is a line from left to right, and a vertical separator is a line from top to bottom.}
        values {horizontal vertical}
        example {
            ttk::separator .tspor -orient vertical
            .tspor cget -orient
        } vertical
        error {ttk::separator .tspor2 -orient diagonal} {bad orient "diagonal": must be horizontal or vertical} {TCL LOOKUP INDEX orient diagonal}
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TSeparator` or a style of the script such as `Accent.TSeparator`.}
        description {
            An empty value uses the style `TSeparator`. A style name of the script ends with the name of the base style, such as `Accent.TSeparator`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TSeparator -foreground white
            ttk::separator .tspsy -style Accent.TSeparator
            .tspsy cget -style
        } Accent.TSeparator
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
            ttk::separator .tsptf -takefocus 1
            .tsptf cget -takefocus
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
        see {{ttk::separator instate}}
        example {
            ttk::separator .tspsx
            .tspsx state {disabled}
        } !disabled
        example {
            ttk::separator .tspsx2
            .tspsx2 state {disabled invalid}
            .tspsx2 instate {disabled invalid}
        } 1
        example {
            ttk::separator .tspsx3
            set undo [.tspsx3 state readonly]
            .tspsx3 state $undo
            .tspsx3 instate readonly
        } 0
        error {ttk::separator .tspsx4; .tspsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::separator .tspsx5; .tspsx5 state a b} {wrong # args: should be ".tspsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::separator state}}
        example {
            ttk::separator .tspis
            .tspis state disabled
            list [.tspis instate disabled] [.tspis instate !disabled]
        } {1 0}
        example {
            ttk::separator .tspis2
            .tspis2 instate !disabled {list ok}
        } ok
        error {ttk::separator .tspis3; .tspis3 instate} {wrong # args: should be ".tspis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::separator .tspis4; .tspis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `separator`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::separator state}}
        example {
            ttk::separator .tspid
            .tspid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::separator .tspid2; .tspid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::separator .tspid3; .tspid3 identify 1} {wrong # args: should be ".tspid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::separator configure}}
        example {
            ttk::separator .tspcg -cursor hand2
            .tspcg cget -cursor
        } hand2
        error {ttk::separator .tspcg3; .tspcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::separator .tspcg4; .tspcg4 cget} {wrong # args: should be ".tspcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::separator cget}}
        example {
            ttk::separator .tspcf -cursor hand2
            .tspcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::separator .tspcf3
            llength [.tspcf3 configure]
        } 5
        error {ttk::separator .tspcf4; .tspcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::separator .tspcf5; .tspcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
