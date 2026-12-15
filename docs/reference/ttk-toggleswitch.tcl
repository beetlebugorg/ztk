# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The widget reference: ttk::toggleswitch. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::toggleswitch {
    area ttk
    kind widget
    since 1.0.0-beta.19
    synopsis {ttk::toggleswitch PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed switch: a track and a knob that the user turns on and off.}
    description {
        Makes a switch with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The switch is on or off: the switch state. `switchstate` and `toggle` set it, write `-onvalue` or `-offvalue` to the variable of `-variable`, and run `-command` when the state changed.

        The switch follows its variable: it is on, with the state flag `selected`, while the variable has the value of `-onvalue`. A write of the variable runs no command. While the variable does not exist, the switch has the flag `invalid`.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the switch is `Toggleswitch`. Tk added the widget in 9.1; ztk has it in each release of Tcl. In ztk the switch uses the code of the classic `checkbutton` and draws a fully rounded track, with the text before it.
    }
    returns {PATHNAME.}
    difference {The look and the size of the track are the look of ztk. Tk 9.1 draws the elements of each theme, and creates them with the commands `ttk::toggleswitch::CreateElements_THEME`, which ztk does not have.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`.}
    see {ttk::checkbutton {ttk::toggleswitch switchstate} {ttk::toggleswitch toggle}}
    binding <Enter> {The pointer is over the switch: the state `active`.}
    binding <Leave> {The pointer leaves the switch, and the state `active` goes.}
    binding <Button-1> {A press sets the state `pressed`.}
    binding <B1-Motion> {A drag of 3 pixels or more moves the knob with the pointer, as `set` does.}
    binding <ButtonRelease-1> {After a drag, turns the switch on when the knob is past the middle of the track, else off. With no drag, a release over the switch toggles it, as `toggle` does.}
    binding <Key-space> {Toggles the switch, as `toggle` does.}
    state selected {The switch is on: the knob is at the right end.}
    state invalid {The variable does not exist.}
    state active {The pointer is over the switch.}
    state pressed {Button 1 is down on the switch.}
    state focus {The switch has the keyboard focus.}
    state disabled {The switch does not change, and the theme draws it grayed.}
    example {
        ttk::toggleswitch .wifi -text "Wi-Fi" -variable wifi
        .wifi toggle
        list $wifi [.wifi switchstate]
    } {1 1}
    example {winfo class [ttk::toggleswitch .bt]} Toggleswitch
    error {ttk::toggleswitch .x -foo b} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {ttk::toggleswitch .no.c} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces `Toggleswitch` in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::toggleswitch .tscl -class Fancy
            winfo class .tscl
        } Fancy
        error {
            ttk::toggleswitch .tscl2
            .tscl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -command {
        value SCRIPT
        type script
        default {}
        dbname command
        dbclass Command
        summary {The script that runs when `switchstate`, `toggle`, or the user changes the switch state.}
        description {
            The script runs at the global level after the switch sets its variable, and its result is the result of `switchstate` or `toggle`. A write of the variable and a `switchstate` that keeps the state run no script.
        }
        example {
            ttk::toggleswitch .tscm -variable tscm -command {lappend ::tslog $::tscm}
            .tscm toggle
            .tscm switchstate 1
            set tscm 0
            set ::tslog
        } 1
        error {
            ttk::toggleswitch .tscm2 -command {error boom}
            .tscm2 toggle
        } boom NONE
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the widget.}
        description {
            A cursor name of Tk, such as `hand2`. An empty value uses the cursor of the parent.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::toggleswitch .tscu -cursor hand2
            .tscu cget -cursor
        } hand2
    }
    option -offvalue {
        value VALUE
        type string
        default 0
        dbname offValue
        dbclass OffValue
        summary {The value of the variable while the switch is off.}
        description {Turning the switch off sets the variable to this value.}
        noerrors {Each string is a valid value.}
        example {
            ttk::toggleswitch .tsof -variable tsof -offvalue no
            .tsof switchstate 0
            set tsof
        } no
    }
    option -onvalue {
        value VALUE
        type string
        default 1
        dbname onValue
        dbclass OnValue
        summary {The value of the variable while the switch is on.}
        description {Turning the switch on sets the variable to this value. The switch is on while the variable has this value.}
        noerrors {Each string is a valid value.}
        example {
            ttk::toggleswitch .tson -variable tson -onvalue yes
            set tson yes
            .tson switchstate
        } 1
    }
    option -size {
        value SIZE
        type {1, 2, or 3}
        default 2
        dbname size
        dbclass Size
        summary {The size of the track: 1, 2, or 3.}
        description {
            A larger size makes a larger track and knob. A change of the size changes `-style` too, when the style has one of the forms of the sizes: `Toggleswitch2` becomes `Toggleswitch3`, and `My.ToggleswitchEx2` becomes `My.ToggleswitchEx3`. When one `configure` gives `-size` and `-style`, `-size` wins.
        }
        example {
            ttk::toggleswitch .tssz1 -size 1
            ttk::toggleswitch .tssz3 -size 3
            list [expr {[winfo reqwidth .tssz3] > [winfo reqwidth .tssz1]}] [.tssz3 cget -style]
        } {1 Toggleswitch3}
        error {ttk::toggleswitch .tssz2 -size 4} {bad size "4": must be 1, 2, or 3} {TCL LOOKUP INDEX size 4}
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the switch, which follows `-size` and the text.}
        description {
            The style is `Toggleswitch` and the size, such as `Toggleswitch2`, for a switch with no text, and `ToggleswitchEx` and the size for a switch with a `-text` or a `-width` other than 0. A prefix such as `My.` stays. A style of one of these forms sets `-size` to its last digit. The create gives `-size` its default 2, which wins over the size of a `-style` of the same call.
        }
        noerrors {ztk stores each style name; a name of another form stays as it is.}
        example {
            ttk::toggleswitch .tssy -text Sound
            .tssy configure -style My.Toggleswitch3
            list [.tssy cget -style] [.tssy cget -size]
        } {My.ToggleswitchEx3 3}
        example {
            ttk::toggleswitch .tssy2 -style My.Toggleswitch3
            .tssy2 cget -style
        } My.Toggleswitch2
    }
    option -takefocus {
        value VALUE
        type {boolean, empty, or script}
        default ttk::takefocus
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the widget.}
        description {
            `1` puts the widget in the order of the Tab key, and `0` leaves it out. A script, such as the default `ttk::takefocus`, runs with the path of the widget appended, and its result is the answer.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::toggleswitch .tstf -takefocus 0
            .tstf cget -takefocus
        } 0
    }
    option -text {
        value TEXT
        type string
        default {}
        dbname text
        dbclass Text
        summary {The text before the track.}
        description {
            The text that the switch shows at the left of its track. A text that is not empty gives the style the form `ToggleswitchEx`.
        }
        noerrors {Each string is a valid text.}
        example {
            ttk::toggleswitch .tstx
            set w [winfo reqwidth .tstx]
            .tstx configure -text "Dark mode"
            list [expr {[winfo reqwidth .tstx] > $w}] [.tstx cget -style]
        } {1 ToggleswitchEx2}
    }
    option -textvariable {
        value VAR
        type {variable name}
        default {}
        dbname textVariable
        dbclass Variable
        summary {A global variable whose value is the text of the switch.}
        description {
            The switch shows the value of the global variable VAR in place of `-text`, and changes its text when the variable changes.
        }
        noerrors {Each name is a valid variable name.}
        example {
            set tstitle Sound
            ttk::toggleswitch .tstv -textvariable tstitle
            set w [winfo reqwidth .tstv]
            set tstitle "Sound effects"
            expr {[winfo reqwidth .tstv] > $w}
        } 1
    }
    option -underline {
        value INDEX
        type integer
        default -1
        dbname underline
        dbclass Underline
        summary {The index of a character of the text to underline, for a keyboard shortcut.}
        description {
            The index from 0 of the character of `-text` to underline. -1 underlines no character.
        }
        example {
            ttk::toggleswitch .tsun -text Sound -underline 0
            .tsun cget -underline
        } 0
        error {ttk::toggleswitch .tsun2 -underline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::toggleswitch .tsun2 -underline x} {bad index "x": must be integer?[+-]integer?, end?[+-]integer?, or ""} NONE -tcl 9.1
    }
    option -variable {
        value VAR
        type {variable name}
        default {}
        dbname variable
        dbclass Variable
        summary {The global variable that holds the value of the switch.}
        description {
            The switch sets the variable to `-onvalue` or `-offvalue`, and shows the value that the variable has. The default is a variable with the name of the path of the widget, such as `::.wifi`. The switch does not set the variable before the first change.
        }
        noerrors {Each name is a valid variable name.}
        example {
            ttk::toggleswitch .tsva
            list [.tsva cget -variable] [info exists ::.tsva] [.tsva state]
        } {.tsva 0 invalid}
    }
    option -width {
        value CHARS
        type integer
        default 0
        dbname width
        dbclass Width
        summary {The width of the text in average characters of the font.}
        description {
            A value other than 0 sets the width of the text before the track, and gives the style the form `ToggleswitchEx`.
        }
        noerrors {ztk stores each value at `configure`.}
        example {
            ttk::toggleswitch .tswi -width 10
            list [expr {[winfo reqwidth .tswi] > 50}] [.tswi cget -style]
        } {1 ToggleswitchEx2}
    }
    subcommand switchstate {
        synopsis {PATHNAME switchstate ?BOOLEAN?}
        summary {Gives the switch state, or turns the switch on or off.}
        description {
            With no argument, gives 1 when the switch is on and 0 when it is off. With BOOLEAN, turns the switch on or off and sets the variable to `-onvalue` or `-offvalue`. When the state changed and `-command` is not empty, runs the script at the global level and gives its result. A switch with the flag `disabled` checks BOOLEAN, makes no change, and gives an empty string.
        }
        returns {1 or 0, the result of `-command`, or an empty string.}
        see {{ttk::toggleswitch toggle}}
        example {
            ttk::toggleswitch .tsss -variable tsss
            .tsss switchstate on
            list [.tsss switchstate] $tsss [.tsss instate selected]
        } {1 1 1}
        error {ttk::toggleswitch .tsss2; .tsss2 switchstate maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
        error {ttk::toggleswitch .tsss3; .tsss3 switchstate 1 2} {wrong # args: should be ".tsss3 switchstate ?boolean?"} {TCL WRONGARGS}
    }
    subcommand toggle {
        synopsis {PATHNAME toggle}
        summary {Turns the switch over, as a click does.}
        description {
            Turns a switch that is on off, and a switch that is off on, as `switchstate` does with the opposite state. Runs `-command` and gives its result. A switch with the flag `disabled` makes no change and gives an empty string.
        }
        returns {The result of `-command`, or an empty string.}
        see {{ttk::toggleswitch switchstate}}
        example {
            ttk::toggleswitch .tstg -command {expr {10 * [.tstg switchstate]}}
            .tstg toggle
        } 10
        error {ttk::toggleswitch .tstg2; .tstg2 toggle x} {wrong # args: should be ".tstg2 toggle"} {TCL WRONGARGS}
    }
    subcommand get {
        synopsis {PATHNAME get ?min|max|X?}
        summary {Gives the place of the knob, its two ends, or the place at an x coordinate.}
        description {
            The place of the knob is a number from 0, the left end, to the length of its travel in pixels, the right end. With no argument, gives the place of the knob. `min` and `max` give the two ends. X, an x coordinate in the widget, gives the place of a knob with its center at X, within the two ends. The class bindings use it for a drag.
        }
        returns {A number.}
        see {{ttk::toggleswitch set} {ttk::toggleswitch xcoord}}
        example {
            ttk::toggleswitch .tsgt
            .tsgt switchstate 1
            expr {[.tsgt get] == [.tsgt get max] && [.tsgt get min] == 0}
        } 1
        error {ttk::toggleswitch .tsgt2; .tsgt2 get a b} {wrong # args: should be ".tsgt2 get ?min|max|x?"} {TCL WRONGARGS}
    }
    subcommand set {
        synopsis {PATHNAME set VALUE}
        summary {Moves the knob to a place between the two ends.}
        description {
            Moves the knob to VALUE, within `get min` and `get max`, with no change of the switch state. The knob stays there until the switch state changes. The class bindings use it for a drag.
        }
        returns {An empty string.}
        see {{ttk::toggleswitch get}}
        example {
            ttk::toggleswitch .tsst
            .tsst set 1000
            expr {[.tsst get] == [.tsst get max]}
        } 1
        error {ttk::toggleswitch .tsst2; .tsst2 set} {wrong # args: should be ".tsst2 set value"} {TCL WRONGARGS}
    }
    subcommand xcoord {
        synopsis {PATHNAME xcoord ?VALUE?}
        summary {Gives the x coordinate of the center of the knob at a place.}
        description {
            Gives the x coordinate in the widget of the center of the knob at VALUE, or at the place of the knob with no VALUE.
        }
        returns {An integer.}
        see {{ttk::toggleswitch get}}
        example {
            ttk::toggleswitch .tsxc
            expr {[.tsxc xcoord [.tsxc get max]] > [.tsxc xcoord 0]}
        } 1
        error {ttk::toggleswitch .tsxc2; .tsxc2 xcoord 1 2} {wrong # args: should be ".tsxc2 xcoord ?value?"} {TCL WRONGARGS}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. STATESPEC is a list of flags: a flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::toggleswitch instate}}
        example {
            ttk::toggleswitch .tssx -variable tssx
            set tssx 0
            .tssx state disabled
        } !disabled
        error {ttk::toggleswitch .tssx2; .tssx2 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::toggleswitch state}}
        example {
            ttk::toggleswitch .tsis
            .tsis switchstate 1
            .tsis instate selected
        } 1
        error {ttk::toggleswitch .tsis2; .tsis2 instate} {wrong # args: should be ".tsis2 instate state-spec ?script?"} {TCL WRONGARGS}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. A point outside the widget, or a widget that is not on the screen, gives an empty string.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::toggleswitch state}}
        example {
            ttk::toggleswitch .tsid
            .tsid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::toggleswitch .tsid2; .tsid2 identify 1} {wrong # args: should be ".tsid2 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option.
        }
        returns {The value of the option.}
        see {{ttk::toggleswitch configure}}
        example {
            ttk::toggleswitch .tscg -size 3
            .tscg cget -size
        } 3
        error {ttk::toggleswitch .tscg2; .tscg2 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the widget.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. With pairs of options and values, sets each option in order and gives an empty string.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{ttk::toggleswitch cget}}
        example {
            ttk::toggleswitch .tscf -size 1
            .tscf configure -size
        } {-size size Size 2 1}
        error {ttk::toggleswitch .tscf2; .tscf2 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
