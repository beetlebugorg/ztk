# The widget reference: ttk::scrollbar. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::scrollbar {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::scrollbar PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed scrollbar: a bar that shows and moves the visible part of another widget.}
    description {
        Makes a themed scrollbar with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The scrollbar has a trough and a thumb. The size and the place of the thumb show the visible part of a widget that scrolls, such as a `listbox`, a `text`, or a `ttk::treeview`.

        The link has two sides. The `-yscrollcommand` or `-xscrollcommand` of the other widget calls `set` of the scrollbar. A drag of the thumb, or a click on the trough, calls the `-command` of the scrollbar with `moveto` or `scroll`, and the command is the `yview` or `xview` of the other widget.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the scrollbar is `TScrollbar`, the name of its style.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    difference {The errors of `set`, `get`, `delta`, and `fraction` have the error code `NONE`, and the error of a bad pixel of `delta` is `expected integer`. Tk 8.6.16 gives `TCL WRONGARGS` or `TCL VALUE NUMBER`, and `expected floating-point number`.}
    difference {The modern theme draws no arrows, so `identify` gives `trough` or `thumb`, and the pixels of `delta` and `fraction` differ from Tk 8.6.16. The theme `classic` has the look of Tk on X11.}
    see {ttk::scale ttk::entry {ttk::scrollbar set} {ttk::scrollbar get}}
    binding <Button-1> {A press on the thumb starts a drag. A press on an arrow scrolls one unit, and a press on the trough scrolls one page, toward the press.}
    binding <B1-Motion> {During a drag, the thumb follows the pointer, and the scrollbar runs `-command` with `moveto`.}
    binding <ButtonRelease-1> {Ends the drag.}
    binding <Button-2> {Moves the center of the thumb to the pointer.}
    binding <MouseWheel> {Scrolls a vertical scrollbar, 4 units for each step of the wheel. With Shift, the wheel scrolls a horizontal scrollbar. In Tcl 9.1, as in Tk 9.1, a step scrolls 3 units, and the wheel with or without Shift scrolls a scrollbar of either axis.}
    binding <Key-Up> {Scrolls a vertical scrollbar one unit up. Down scrolls one unit down, and Left and Right do the same for a horizontal scrollbar.}
    binding <Control-Key-Up> {Scrolls a vertical scrollbar one page up. Control-Down, Control-Left, and Control-Right scroll one page.}
    binding <Key-Prior> {Scrolls one page back. Next scrolls one page forward.}
    binding <Key-Home> {Runs `-command` with `moveto 0`.}
    binding <Key-End> {Runs `-command` with `moveto 1`.}
    example {
        listbox .items -yscrollcommand {.sb set}
        ttk::scrollbar .sb -command {.items yview}
        for {set i 0} {$i < 100} {incr i} {.items insert end "Item $i"}
        pack .items .sb -side left -fill y
        update
        lindex [.sb get] 0
    } 0.0
    example {winfo class [ttk::scrollbar .vs]} TScrollbar
    error {ttk::scrollbar .x -width 10} {unknown option "-width"} {TK LOOKUP OPTION -width} -note {The style sets the width of a themed scrollbar.}
    error {
        ttk::scrollbar .twice
        ttk::scrollbar .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::scrollbar .no.s} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::scrollbar} {wrong # args: should be "ttk::scrollbar pathName ?-option value ...?"} {TCL WRONGARGS}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TScrollbar`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::scrollbar .tsrcl -class Fancy
            winfo class .tsrcl
        } Fancy
        example {
            ttk::scrollbar .tsrcl3
            winfo class .tsrcl3
        } TScrollbar
        error {
            ttk::scrollbar .tsrcl2
            .tsrcl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -command {
        value PREFIX
        type script
        default {}
        dbname command
        dbclass Command
        summary {The command prefix that the scrollbar calls to scroll the other widget.}
        description {
            A drag of the thumb calls the prefix with `moveto FRACTION` appended. A click on the trough calls it with `scroll COUNT pages` appended, and the arrows of the theme `classic` with `scroll COUNT units`. The prefix is often `{WIDGET yview}` or `{WIDGET xview}`.
        }
        noerrors {Each string is a valid prefix.}
        example {
            ttk::scrollbar .tsrcm -command {.list yview}
            .tsrcm cget -command
        } {.list yview}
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
            ttk::scrollbar .tsrcu -cursor hand2
            .tsrcu cget -cursor
        } hand2
    }
    option -orient {
        look {vertical horizontal}
        value ORIENT
        type orientation
        default vertical
        dbname orient
        dbclass Orient
        summary {The direction of the scrollbar: `vertical` or `horizontal`.}
        description {A vertical scrollbar scrolls up and down, and a horizontal scrollbar scrolls left and right.}
        values {horizontal vertical}
        example {
            ttk::scrollbar .tsror -orient horizontal
            .tsror cget -orient
        } horizontal
        error {ttk::scrollbar .tsror2 -orient diagonal} {bad orient "diagonal": must be horizontal or vertical} {TCL LOOKUP INDEX orient diagonal}
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TScrollbar` or a style of the script such as `Accent.TScrollbar`.}
        description {
            An empty value uses the style `TScrollbar`. A style name of the script ends with the name of the base style, such as `Accent.TScrollbar`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TScrollbar -foreground white
            ttk::scrollbar .tsrsy -style Accent.TScrollbar
            .tsrsy cget -style
        } Accent.TScrollbar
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
            ttk::scrollbar .tsrtf -takefocus 1
            .tsrtf cget -takefocus
        } 1
    }

    subcommand set {
        synopsis {PATHNAME set FIRST LAST}
        summary {Sets the visible part that the thumb shows.}
        description {
            FIRST and LAST are fractions from 0 to 1: the start and the end of the visible part of the other widget. A value below 0 is 0, a value above 1 is 1, and a LAST below FIRST is FIRST. The scroll command of the other widget calls `set`.
        }
        returns {An empty string.}
        see {{ttk::scrollbar get}}
        example {
            ttk::scrollbar .tsrse
            .tsrse set 0.2 0.5
            .tsrse get
        } {0.2 0.5}
        example {
            ttk::scrollbar .tsrse2
            .tsrse2 set -1 2
            .tsrse2 get
        } {0.0 1.0}
        error {ttk::scrollbar .tsrse3; .tsrse3 set a b} {expected floating-point number but got "a"} NONE
        error {ttk::scrollbar .tsrse4; .tsrse4 set 1} {wrong # args: should be ".tsrse4 set first last"} {TCL WRONGARGS}
    }
    subcommand get {
        synopsis {PATHNAME get}
        summary {Gives the two fractions of the last `set`.}
        description {Gives FIRST and LAST of the last `set`, or `0.0 1.0` before the first `set`.}
        returns {A list of two fractions.}
        see {{ttk::scrollbar set}}
        example {
            ttk::scrollbar .tsrge
            .tsrge get
        } {0.0 1.0}
        error {ttk::scrollbar .tsrge2; .tsrge2 get x} {wrong # args: should be ".tsrge2 get "} {TCL WRONGARGS}
    }
    subcommand delta {
        synopsis {PATHNAME delta DX DY}
        summary {Gives the change of the fraction for a move of the thumb by some pixels.}
        description {
            Gives the change of FIRST that a move of the thumb by DX pixels (horizontal) or DY pixels (vertical) makes. The scrollbar must be on the screen for a useful result.
        }
        returns {A fraction.}
        see {{ttk::scrollbar fraction}}
        example {
            ttk::scrollbar .tsrde
            place .tsrde -x 0 -y 0 -width 16 -height 200
            update
            expr {[.tsrde delta 0 10] > 0}
        } 1
        error {ttk::scrollbar .tsrde2; .tsrde2 delta x 1} {expected integer but got "x"} {TCL VALUE NUMBER}
    }
    subcommand fraction {
        synopsis {PATHNAME fraction X Y}
        summary {Gives the fraction of the trough at a pixel point.}
        description {
            Gives a fraction from 0 to 1 for the point X and Y in the widget: 0 at the start of the trough and 1 at its end. The scrollbar must be on the screen for a useful result.
        }
        returns {A fraction.}
        see {{ttk::scrollbar delta}}
        example {
            ttk::scrollbar .tsrfr
            place .tsrfr -x 0 -y 0 -width 16 -height 200
            update
            .tsrfr fraction 5 100
        } 0.5
        error {ttk::scrollbar .tsrfr2; .tsrfr2 fraction 1} {wrong # args: should be ".tsrfr2 fraction x y"} {TCL WRONGARGS}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::scrollbar instate}}
        example {
            ttk::scrollbar .tsrsx
            .tsrsx state {disabled}
        } !disabled
        example {
            ttk::scrollbar .tsrsx2
            .tsrsx2 state {disabled invalid}
            .tsrsx2 instate {disabled invalid}
        } 1
        example {
            ttk::scrollbar .tsrsx3
            set undo [.tsrsx3 state readonly]
            .tsrsx3 state $undo
            .tsrsx3 instate readonly
        } 0
        error {ttk::scrollbar .tsrsx4; .tsrsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::scrollbar .tsrsx5; .tsrsx5 state a b} {wrong # args: should be ".tsrsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::scrollbar state}}
        example {
            ttk::scrollbar .tsris
            .tsris state disabled
            list [.tsris instate disabled] [.tsris instate !disabled]
        } {1 0}
        example {
            ttk::scrollbar .tsris2
            .tsris2 instate !disabled {list ok}
        } ok
        error {ttk::scrollbar .tsris3; .tsris3 instate} {wrong # args: should be ".tsris3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::scrollbar .tsris4; .tsris4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `thumb`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::scrollbar state}}
        example {
            ttk::scrollbar .tsrid
            .tsrid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::scrollbar .tsrid2; .tsrid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::scrollbar .tsrid3; .tsrid3 identify 1} {wrong # args: should be ".tsrid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::scrollbar configure}}
        example {
            ttk::scrollbar .tsrcg -cursor hand2
            .tsrcg cget -cursor
        } hand2
        error {ttk::scrollbar .tsrcg3; .tsrcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::scrollbar .tsrcg4; .tsrcg4 cget} {wrong # args: should be ".tsrcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::scrollbar cget}}
        example {
            ttk::scrollbar .tsrcf -cursor hand2
            .tsrcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::scrollbar .tsrcf3
            llength [.tsrcf3 configure]
        } 6
        error {ttk::scrollbar .tsrcf4; .tsrcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::scrollbar .tsrcf5; .tsrcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
