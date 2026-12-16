# The widget reference: ttk::scale. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::scale {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::scale PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed scale: a slider that the user drags to pick a number in a range.}
    description {
        Makes a themed scale with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The scale has a trough and a slider. A drag of the slider, a click on the trough, or `set` changes the value in the range of `-from` and `-to`, and then runs `-command`.

        The value is a floating-point number. `-variable` links it to a global variable. The parent of PATHNAME must exist, and PATHNAME must not. The class of the scale is `TScale`, the name of its style.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    difference {`set` gives an empty string. Tk 8.6.16 gives the result of `-command`.}
    difference {The errors of `get` and `set` have the error code `NONE`. Tk 8.6.16 gives `TCL WRONGARGS` or `TCL VALUE NUMBER`.}
    difference {After a change of the variable, `get` gives the string of the variable, such as `7`. Tk 8.6.16 gives a floating-point number, such as `7.0`.}
    difference {The requested length is 4 pixels more than `-length`, and the pixels of `coords` and `get X Y` differ from Tk 8.6.16 by the size of the slider of the theme.}
    see {ttk::spinbox ttk::entry {ttk::scale set} {ttk::scale get}}
    binding <Button-1> {A press on the slider starts a drag, and gives the widget the focus. A press on the trough moves the value one step toward the pointer.}
    binding <B1-Motion> {During a drag, the slider follows the pointer, and the value changes.}
    binding <ButtonRelease-1> {Ends the drag.}
    binding <Control-Button-1> {A press on the trough sets the value to the end of the scale on the side of the pointer: `-from` or `-to`.}
    binding <Button-2> {Sets the value at the pointer.}
    binding <Key-Left> {Moves the value one step toward `-from`. Up does the same.}
    binding <Key-Right> {Moves the value one step toward `-to`. Down does the same.}
    binding <Control-Key-Left> {Moves the value one big step toward `-from`: a tenth of the range. Control-Up does the same.}
    binding <Control-Key-Right> {Moves the value one big step toward `-to`. Control-Down does the same.}
    binding <Key-Home> {Sets the value to `-from`.}
    binding <Key-End> {Sets the value to `-to`.}
    state active {The pointer is over the slider. `hover` is the same flag in ztk.}
    state pressed {Button 1 is down on the slider.}
    state focus {The scale has the keyboard focus.}
    state disabled {The scale ignores the keyboard and the pointer, and the theme draws it grayed.}
    look {{} active pressed focus} -with {-variable ::ref::level -to 100}
    example {
        ttk::scale .volume -from 0 -to 100
        .volume set 40
        .volume get
    } 40.0
    example {winfo class [ttk::scale .speed]} TScale
    error {ttk::scale .x -resolution 1} {unknown option "-resolution"} {TK LOOKUP OPTION -resolution} -note {A themed scale has no `-resolution`. Round the value in `-command`.}
    error {
        ttk::scale .twice
        ttk::scale .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::scale .no.s} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::scale} {wrong # args: should be "ttk::scale pathName ?-option value ...?"} {TCL WRONGARGS}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TScale`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::scale .tsccl -class Fancy
            winfo class .tsccl
        } Fancy
        example {
            ttk::scale .tsccl3
            winfo class .tsccl3
        } TScale
        error {
            ttk::scale .tsccl2
            .tsccl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -command {
        value PREFIX
        type script
        default {}
        dbname command
        dbclass Command
        summary {A command prefix that runs after each change of the value, with the value appended.}
        description {
            The prefix runs at the global level with the new value appended, after a drag, a click, or `set`. A `configure -value` and a change of `-variable` run no command.
        }
        noerrors {Each string is a valid prefix.}
        example {
            ttk::scale .tsccm -from 0 -to 10 -command {lappend ::tsclog}
            .tsccm set 3
            set ::tsclog
        } 3.0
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
            ttk::scale .tsccu -cursor hand2
            .tsccu cget -cursor
        } hand2
    }
    option -from {
        value NUMBER
        type double
        default 0
        dbname from
        dbclass From
        summary {The number at the left or the top end of the scale.}
        description {`set` keeps the value between `-from` and `-to`. `-from` can be larger than `-to`, for a scale that counts down.}
        example {
            ttk::scale .tscfr -from 0 -to 100
            .tscfr set 50
            .tscfr set -5
            .tscfr get
        } 0.0
        error {ttk::scale .tscfr2 -from x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -length {
        look {60 100 200} -with {-variable ::ref::level -to 100}
        value DISTANCE
        type {screen distance}
        default 100
        dbname length
        dbclass Length
        summary {The length of the long side of the widget.}
        description {The width of a horizontal widget, or the height of a vertical widget. A geometry manager can stretch the widget to another length.}
        example {
            ttk::scale .tscle -length 100
            ttk::scale .tscle200 -length 200
            expr {[winfo reqwidth .tscle200] - [winfo reqwidth .tscle]}
        } 100
        error {ttk::scale .tscle2 -length x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::scale .tscle2 -length x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -orient {
        look {horizontal vertical} -with {-variable ::ref::level -to 100}
        value ORIENT
        type orientation
        default horizontal
        dbname orient
        dbclass Orient
        summary {The direction of the widget: `horizontal` or `vertical`.}
        description {A horizontal widget runs from left to right, and a vertical widget from top to bottom.}
        values {horizontal vertical}
        example {
            ttk::scale .tscor -orient vertical
            expr {[winfo reqheight .tscor] > [winfo reqwidth .tscor]}
        } 1
        error {ttk::scale .tscor2 -orient diagonal} {bad orient "diagonal": must be horizontal or vertical} {TCL LOOKUP INDEX orient diagonal}
    }
    option -state {
        value STATE
        type string
        default normal
        dbname state
        dbclass State
        summary {A state for compatibility with the classic widgets: `normal` or `disabled`.}
        description {
            `disabled` sets the state flag `disabled`: the user cannot move the slider, and `set` makes no change. `normal` clears the flag. ztk stores each other value with no check.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does.}
        example {
            ttk::scale .tscst -state disabled
            .tscst set 0.5
            .tscst get
        } 0 -tcl 8.6
        example {
            ttk::scale .tscst -state disabled
            .tscst set 0.5
            .tscst get
        } 0.0 -tcl 9.1
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TScale` or a style of the script such as `Accent.TScale`.}
        description {
            An empty value uses the style `TScale`. A style name of the script ends with the name of the base style, such as `Accent.TScale`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TScale -foreground white
            ttk::scale .tscsy -style Accent.TScale
            .tscsy cget -style
        } Accent.TScale
    }
    option -takefocus {
        value VALUE
        type {boolean, empty, or script}
        default ttk::takefocus
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the widget.}
        description {
            `1` puts the widget in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk. A script, such as the default `ttk::takefocus`, runs with the path of the widget appended, and its result is the answer. `ttk::takefocus` gives 1 when the widget is not disabled and is viewable.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::scale .tsctf -takefocus 0
            .tsctf cget -takefocus
        } 0
    }
    option -to {
        value NUMBER
        type double
        default 1.0
        dbname to
        dbclass To
        summary {The number at the right or the bottom end of the scale.}
        description {`set` keeps the value between `-from` and `-to`.}
        example {
            ttk::scale .tscto -from 0 -to 100
            .tscto set 200
            .tscto get
        } 100.0
        error {ttk::scale .tscto2 -to x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -value {
        look {0 40 100} -with {-to 100}
        value NUMBER
        type double
        default 0
        dbname value
        dbclass Value
        summary {The current value of the scale.}
        description {A `configure` of the value moves the slider and runs no `-command`. With `-variable`, the variable also gets the value.}
        example {
            ttk::scale .tscva -from 0 -to 100 -value 30
            .tscva get
        } 30
        error {ttk::scale .tscva2 -value x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -variable {
        value VAR
        type {variable name}
        default {}
        dbname variable
        dbclass Variable
        summary {A global variable linked to the value of the scale.}
        description {
            A change of the value sets the variable, and a change of the variable moves the slider. The scale does not create the variable before the first change of the value.
        }
        noerrors {Each name is a valid variable name.}
        example {
            ttk::scale .tscvr -from 0 -to 10 -variable tscvr
            .tscvr set 2
            set tscvr
        } 2.0
    }

    subcommand get {
        synopsis {PATHNAME get ?X Y?}
        summary {Gives the value of the scale, or the value at a point.}
        description {
            With no argument, gives the value. With X and Y, gives the value that the slider has at the pixel X and Y of the widget.
        }
        returns {A number.}
        see {{ttk::scale set} {ttk::scale coords}}
        example {
            ttk::scale .tscge -from 0 -to 10
            .tscge set 7
            .tscge get
        } 7.0
        error {ttk::scale .tscge2; .tscge2 get 1 2 3} {wrong # args: should be ".tscge2 get ?x y?"} {TCL WRONGARGS}
    }
    subcommand set {
        synopsis {PATHNAME set VALUE}
        summary {Sets the value of the scale and runs its command.}
        description {
            Sets the value to VALUE, kept between `-from` and `-to`, and runs `-command` with the value appended. A scale with the flag `disabled` makes no change.
        }
        returns {An empty string.}
        see {{ttk::scale get}}
        example {
            ttk::scale .tscse -from 0 -to 100
            .tscse set 250
            .tscse get
        } 100.0
        error {ttk::scale .tscse2; .tscse2 set x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
        error {ttk::scale .tscse3; .tscse3 set} {wrong # args: should be ".tscse3 set value"} {TCL WRONGARGS}
    }
    subcommand coords {
        synopsis {PATHNAME coords ?VALUE?}
        summary {Gives the pixel point of the center of the slider for a value.}
        description {
            Gives the x and y in the widget of the center of the slider for VALUE, or for the current value with no VALUE. The widget must be on the screen for a useful result.
        }
        returns {A list of two integers.}
        see {{ttk::scale get}}
        example {
            ttk::scale .tscco -from 0 -to 10 -length 200
            pack .tscco
            update
            lassign [.tscco coords 0] x0
            lassign [.tscco coords 10] x1
            expr {$x1 > $x0}
        } 1
        error {ttk::scale .tscco2; .tscco2 coords x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::scale instate}}
        example {
            ttk::scale .tscsx
            .tscsx state {disabled}
        } !disabled
        example {
            ttk::scale .tscsx2
            .tscsx2 state {disabled invalid}
            .tscsx2 instate {disabled invalid}
        } 1
        example {
            ttk::scale .tscsx3
            set undo [.tscsx3 state readonly]
            .tscsx3 state $undo
            .tscsx3 instate readonly
        } 0
        error {ttk::scale .tscsx4; .tscsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::scale .tscsx5; .tscsx5 state a b} {wrong # args: should be ".tscsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::scale state}}
        example {
            ttk::scale .tscis
            .tscis state disabled
            list [.tscis instate disabled] [.tscis instate !disabled]
        } {1 0}
        example {
            ttk::scale .tscis2
            .tscis2 instate !disabled {list ok}
        } ok
        error {ttk::scale .tscis3; .tscis3 instate} {wrong # args: should be ".tscis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::scale .tscis4; .tscis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `trough`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::scale state}}
        example {
            ttk::scale .tscid
            .tscid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::scale .tscid2; .tscid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::scale .tscid3; .tscid3 identify 1} {wrong # args: should be ".tscid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::scale configure}}
        example {
            ttk::scale .tsccg -cursor hand2
            .tsccg cget -cursor
        } hand2
        error {ttk::scale .tsccg3; .tsccg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::scale .tsccg4; .tsccg4 cget} {wrong # args: should be ".tsccg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::scale cget}}
        example {
            ttk::scale .tsccf -cursor hand2
            .tsccf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::scale .tsccf3
            llength [.tsccf3 configure]
        } 12
        error {ttk::scale .tsccf4; .tsccf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::scale .tsccf5; .tsccf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
