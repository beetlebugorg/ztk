# The widget reference: ttk::progressbar. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::progressbar {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::progressbar PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed progress bar: a bar that shows how much of a task is done, or that a task runs.}
    description {
        Makes a themed progress bar with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The bar has a track and a bar inside it.

        In the mode `determinate`, the bar fills the fraction `-value / -maximum` of the track, and a change of the value eases from the shown length. In the mode `indeterminate`, a short bar moves along the track to show that a task runs. `start` moves the bar with a timer, and `stop` ends the timer.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the progress bar is `TProgressbar`, the name of its style.

        The style gives the type of the progress bar. Each type works in the two modes, and a bar with no `-style` is the bar of Tk:

        | Type | Style | Determinate | Indeterminate |
        |---|---|---|---|
        | Bar | `Horizontal.TProgressbar`, `Vertical.TProgressbar` | A bar that fills | A block that moves |
        | Ring | `Ring.TProgressbar` | An arc that fills clockwise from 12 o'clock over a dim track | An arc of a quarter turn that turns |
        | Spinner | `Spinner.TProgressbar` | The 12 ticks around a circle light up in order | The ticks light in turn, with a fading tail |
        | Segments | `Segments.Horizontal.TProgressbar`, `Segments.Vertical.TProgressbar` | Cells that light up | One lit cell that moves |
        | Line | `Line.Horizontal.TProgressbar` | A thin line along the top edge | A short line that runs |

        `-length` is the diameter of a ring and a spinner. The `-thickness` of the style, as in `ttk::style configure Ring.TProgressbar -thickness 6`, is the width of the stroke of a ring, of a tick of a spinner, and of a line. The track has the color of the part `trough` and the lit part the color of `bar`.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    difference {The errors of `step` and `start` have the error code `NONE`. Tk 8.6.16 gives `TCL WRONGARGS` or `TCL VALUE NUMBER`. The error of `-phase` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The types ring, spinner, segments, and line, and their layouts, are of ztk. Tk 8.6.16 has no layout for their styles.}
    difference {A vertical bar asks for 8 pixels more than `-length`. Tk 8.6.16 asks for `-length`.}
    see {ttk::scale ttk::label {ttk::progressbar step} {ttk::progressbar start}}
    example {
        ttk::progressbar .load -maximum 10
        .load step 4
        .load cget -value
    } 4.0
    example {winfo class [ttk::progressbar .busy -mode indeterminate]} TProgressbar
    example {
        ttk::progressbar .ring -style Ring.TProgressbar -length 48 -value 40
        list [winfo reqwidth .ring] [winfo reqheight .ring]
    } {48 48}
    error {ttk::progressbar .x -mode spin} {bad mode "spin": must be determinate or indeterminate} {TCL LOOKUP INDEX mode spin}
    error {
        ttk::progressbar .twice
        ttk::progressbar .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::progressbar .no.p} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::progressbar} {wrong # args: should be "ttk::progressbar pathName ?-option value ...?"} {TCL WRONGARGS}
    option -anchor {
        value ANCHOR
        type anchor
        default {}
        dbname anchor
        dbclass Anchor
        tcl 9.1
        summary {Where the text goes in the track, in Tcl 9.1 mode.}
        description {The place of the `-text` of a horizontal bar in its track, as for `-anchor` of a label. An empty value puts the text in the center. Tk 9 has this option, so it exists only in Tcl 9.1 mode.}
        example {
            ttk::progressbar .tpban -anchor e
            .tpban cget -anchor
        } e
        error {ttk::progressbar .tpban2 -anchor x} {bad anchor "x": must be n, ne, e, se, s, sw, w, nw, center, or ""} {TCL LOOKUP INDEX anchor x}
    }
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TProgressbar`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::progressbar .tpbcl -class Fancy
            winfo class .tpbcl
        } Fancy
        example {
            ttk::progressbar .tpbcl3
            winfo class .tpbcl3
        } TProgressbar
        error {
            ttk::progressbar .tpbcl2
            .tpbcl2 configure -class Other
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
            ttk::progressbar .tpbcu -cursor hand2
            .tpbcu cget -cursor
        } hand2
    }
    option -font {
        value FONT
        type font
        default {}
        dbname font
        dbclass Font
        tcl 9.1
        summary {The font of the text, in Tcl 9.1 mode.}
        description {The font of the `-text` of a horizontal bar. An empty value takes the font of the style. A horizontal bar with a text is as high as the text too. Tk 9 has this option, so it exists only in Tcl 9.1 mode.}
        example {
            ttk::progressbar .tpbfo -text Hello -font {Helvetica 24}
            expr {[winfo reqheight .tpbfo] > [font metrics {Helvetica 24} -linespace]}
        } 1
        error {ttk::progressbar .tpbfo2 -font {Helvetica 12 bogus}} {unknown font style "bogus"} {TK LOOKUP FONT_STYLE bogus}
    }
    option -foreground {
        value COLOR
        type color
        default {}
        dbname textColor
        dbclass TextColor
        tcl 9.1
        summary {The color of the text, in Tcl 9.1 mode.}
        description {The color of the `-text` of a horizontal bar. An empty value takes the color of the style. Tk 9 has this option, so it exists only in Tcl 9.1 mode.}
        example {
            ttk::progressbar .tpbfg -foreground green
            .tpbfg cget -foreground
        } green
        error {ttk::progressbar .tpbfg2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -justify {
        value JUSTIFY
        type justify
        default {}
        dbname justify
        dbclass Justify
        tcl 9.1
        summary {How the lines of the text line up, in Tcl 9.1 mode.}
        description {The justification of the lines of the `-text` of a horizontal bar: `left`, `center`, or `right`. An empty value lines them up on the left. Tk 9 has this option, so it exists only in Tcl 9.1 mode.}
        example {
            ttk::progressbar .tpbju -justify center
            .tpbju cget -justify
        } center
        error {ttk::progressbar .tpbju2 -justify middle} {bad justification "middle": must be left, right, center, or ""} {TCL LOOKUP INDEX justification middle}
    }
    option -length {
        look {60 100 200} -with {-value 40}
        value DISTANCE
        type {screen distance}
        default 100
        dbname length
        dbclass Length
        summary {The length of the track.}
        description {The width of a horizontal bar, or the height of a vertical bar. A geometry manager can stretch the bar to another length.}
        example {
            ttk::progressbar .tpble -length 200
            winfo reqwidth .tpble
        } 200
        error {ttk::progressbar .tpble2 -length x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::progressbar .tpble2 -length x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -maximum {
        look {100 50} -with {-value 40}
        value NUMBER
        type double
        default 100
        dbname maximum
        dbclass Maximum
        summary {The value of a full bar.}
        description {The bar fills the fraction `-value / -maximum` of the track. A `step` past the maximum goes on from 0.}
        example {
            ttk::progressbar .tpbma -maximum 10
            .tpbma step 25
            .tpbma cget -value
        } 5.0
        error {ttk::progressbar .tpbma2 -maximum x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -mode {
        look {determinate indeterminate} -with {-value 40}
        value MODE
        type mode
        default determinate
        dbname mode
        dbclass ProgressMode
        summary {Whether the bar shows an amount of work or only that a task runs.}
        description {The mode sets how the bar draws the value.}
        choice determinate {The bar fills the fraction `-value / -maximum` of the track.}
        choice indeterminate {A short bar moves back and forth along the track, and `-value` sets its place.}
        example {
            ttk::progressbar .tpbmo -mode indeterminate
            .tpbmo cget -mode
        } indeterminate
        error {ttk::progressbar .tpbmo2 -mode bogus} {bad mode "bogus": must be determinate or indeterminate} {TCL LOOKUP INDEX mode bogus}
    }
    option -orient {
        look {horizontal vertical} -with {-value 40}
        value ORIENT
        type orientation
        default horizontal
        dbname orient
        dbclass Orient
        summary {The direction of the widget: `horizontal` or `vertical`.}
        description {A horizontal widget runs from left to right, and a vertical widget from top to bottom.}
        values {horizontal vertical}
        example {
            ttk::progressbar .tpbor -orient vertical
            expr {[winfo reqheight .tpbor] > [winfo reqwidth .tpbor]}
        } 1
        error {ttk::progressbar .tpbor2 -orient diagonal} {bad orient "diagonal": must be horizontal or vertical} {TCL LOOKUP INDEX orient diagonal}
    }
    option -phase {
        value INTEGER
        type integer
        default 0
        dbname phase
        dbclass Phase
        summary {A counter for the animation of a theme.}
        description {Tk keeps the option for a theme that animates the bar. ztk stores the value, and `step` does not change it.}
        example {
            ttk::progressbar .tpbph
            .tpbph step
            .tpbph cget -phase
        } 0
        error {ttk::progressbar .tpbph2 -phase x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::progressbar .tpbph2 -phase x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TProgressbar` or a style of the script such as `Accent.TProgressbar`.}
        description {
            An empty value uses the style `TProgressbar`. A style name of the script ends with the name of the base style, such as `Accent.TProgressbar`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TProgressbar -foreground white
            ttk::progressbar .tpbsy -style Accent.TProgressbar
            .tpbsy cget -style
        } Accent.TProgressbar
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
            ttk::progressbar .tpbtf -takefocus 1
            .tpbtf cget -takefocus
        } 1
    }
    option -text {
        value STRING
        type string
        default {}
        dbname text
        dbclass Text
        tcl 9.1
        summary {A text on the bar, in Tcl 9.1 mode.}
        description {A text that a horizontal bar shows in its track, such as the percent done. A newline starts a new line. A vertical bar shows no text. Tk 9 has this option, so it exists only in Tcl 9.1 mode.}
        example {
            ttk::progressbar .tpbte -text "40 %" -value 40
            .tpbte cget -text
        } {40 %}
        noerrors {Any string is a text.}
    }
    option -value {
        look {0 40 100}
        value NUMBER
        type double
        default 0.0
        dbname value
        dbclass Value
        summary {The current value of the bar.}
        description {In the mode `determinate`, the value sets the length of the bar. A value above `-maximum` draws a full bar and stays as it is.}
        example {
            ttk::progressbar .tpbva -value 150
            .tpbva cget -value
        } 150
        error {ttk::progressbar .tpbva2 -value x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -variable {
        value VAR
        type {variable name}
        default {}
        dbname variable
        dbclass Variable
        summary {A global variable linked to the value of the bar.}
        description {A change of the variable sets `-value`, and `step` sets the variable. The bar does not create the variable.}
        noerrors {Each name is a valid variable name.}
        example {
            ttk::progressbar .tpbvr -variable tpbvr
            set tpbvr 30
            .tpbvr step 5
            set tpbvr
        } 35.0
    }

    option -wraplength {
        value DISTANCE
        type {screen distance}
        default {}
        dbname wrapLength
        dbclass WrapLength
        tcl 9.1
        summary {The width at which the text breaks into lines, in Tcl 9.1 mode.}
        description {A line of the `-text` of a horizontal bar that gets wider than this distance breaks at a space, as for `-wraplength` of a label. An empty value or 0 breaks no line. Tk 9 has this option, so it exists only in Tcl 9.1 mode.}
        example {
            ttk::progressbar .tpbwr -wraplength 100
            .tpbwr cget -wraplength
        } 100
        error {ttk::progressbar .tpbwr2 -wraplength x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS}
    }
    subcommand step {
        synopsis {PATHNAME step ?AMOUNT?}
        summary {Adds an amount to the value.}
        description {
            Adds AMOUNT, or 1 with no AMOUNT, to `-value`. A sum at or past `-maximum` goes on from 0, as the sum modulo `-maximum`.
        }
        returns {An empty string.}
        see {{ttk::progressbar start}}
        example {
            ttk::progressbar .tpbst
            .tpbst step
            .tpbst step 10
            .tpbst cget -value
        } 11.0
        error {ttk::progressbar .tpbst2; .tpbst2 step x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
        error {ttk::progressbar .tpbst3; .tpbst3 step 1 2} {wrong # args: should be ".tpbst3 step ?stepAmount?"} {TCL WRONGARGS} -tcl 8.6
        error {ttk::progressbar .tpbst4; .tpbst4 step 1 2} {wrong # args: should be ".tpbst4 step ?amount?"} {TCL WRONGARGS} -tcl 9.1
    }
    subcommand start {
        synopsis {PATHNAME start ?INTERVAL? ?AMOUNT?}
        summary {Starts a timer that calls `step` at each interval.}
        description {
            Calls `step AMOUNT` every INTERVAL milliseconds until `stop`. The default INTERVAL is 50, and the default AMOUNT is 1. The timer is an `after` timer, so it runs only while the event loop runs. Use it with the mode `indeterminate` for a task of unknown length.
        }
        returns {An empty string.}
        see {{ttk::progressbar stop} {ttk::progressbar step}}
        example {
            ttk::progressbar .tpbsa -mode indeterminate
            .tpbsa start 10
            after 100 {set ::tpbdone 1}
            vwait ::tpbdone
            set moved [expr {[.tpbsa cget -value] > 0}]
            .tpbsa stop
            list $moved [.tpbsa cget -value]
        } {1 0}
        error {ttk::progressbar .tpbsa2; .tpbsa2 start x} {bad argument "x": must be cancel, idle, info, or an integer} NONE
    }
    subcommand stop {
        synopsis {PATHNAME stop}
        summary {Stops the timer of `start`.}
        description {Ends the timer of `start`. The value keeps its last step. A bar with no timer makes no change.}
        returns {An empty string.}
        see {{ttk::progressbar start}}
        example {
            ttk::progressbar .tpbso
            .tpbso stop
        } {}
        error {ttk::progressbar .tpbso2; .tpbso2 stop x} {wrong # args: should be "::ttk::progressbar::stop pb"} {TCL WRONGARGS}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::progressbar instate}}
        example {
            ttk::progressbar .tpbsx
            .tpbsx state {disabled}
        } !disabled
        example {
            ttk::progressbar .tpbsx2
            .tpbsx2 state {disabled invalid}
            .tpbsx2 instate {disabled invalid}
        } 1
        example {
            ttk::progressbar .tpbsx3
            set undo [.tpbsx3 state readonly]
            .tpbsx3 state $undo
            .tpbsx3 instate readonly
        } 0
        error {ttk::progressbar .tpbsx4; .tpbsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::progressbar .tpbsx5; .tpbsx5 state a b} {wrong # args: should be ".tpbsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::progressbar state}}
        example {
            ttk::progressbar .tpbis
            .tpbis state disabled
            list [.tpbis instate disabled] [.tpbis instate !disabled]
        } {1 0}
        example {
            ttk::progressbar .tpbis2
            .tpbis2 instate !disabled {list ok}
        } ok
        error {ttk::progressbar .tpbis3; .tpbis3 instate} {wrong # args: should be ".tpbis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::progressbar .tpbis4; .tpbis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `pbar`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::progressbar state}}
        example {
            ttk::progressbar .tpbid
            .tpbid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::progressbar .tpbid2; .tpbid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::progressbar .tpbid3; .tpbid3 identify 1} {wrong # args: should be ".tpbid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::progressbar configure}}
        example {
            ttk::progressbar .tpbcg -cursor hand2
            .tpbcg cget -cursor
        } hand2
        error {ttk::progressbar .tpbcg3; .tpbcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::progressbar .tpbcg4; .tpbcg4 cget} {wrong # args: should be ".tpbcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::progressbar cget}}
        example {
            ttk::progressbar .tpbcf -cursor hand2
            .tpbcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::progressbar .tpbcf3
            llength [.tpbcf3 configure]
        } 11 -tcl 8.6
        example {
            ttk::progressbar .tpbcf3
            llength [.tpbcf3 configure]
        } 17 -tcl 9.1 -note {Tcl 9.1 mode has the six options of the text of Tk 9.1.}
        error {ttk::progressbar .tpbcf4; .tpbcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::progressbar .tpbcf5; .tpbcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
