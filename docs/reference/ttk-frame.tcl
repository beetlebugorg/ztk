# The widget reference: ttk::frame. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::frame {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::frame PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed frame: a container that groups other widgets, with an optional border.}
    description {
        Makes a themed frame with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A frame shows no content of its own. Its children go in it with `pack`, `grid`, or `place`.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the frame is `TFrame`, the name of its style. In ztk the frame uses the code and the CSS rules of the classic `frame`.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    see {ttk::label ttk::button {ttk::frame configure}}
    example {
        ttk::frame .form -padding 8
        ttk::label .form.name -text Name
        pack .form.name
        winfo children .form
    } .form.name
    example {winfo class [ttk::frame .box]} TFrame
    error {ttk::frame .x -text a} {unknown option "-text"} {TK LOOKUP OPTION -text} -note {A frame has no text. Use `ttk::labelframe` for a frame with a title.}
    error {
        ttk::frame .twice
        ttk::frame .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::frame .no.f} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::frame} {wrong # args: should be "ttk::frame pathName ?-option value ...?"} {TCL WRONGARGS}
    option -borderwidth {
        look {0 1 4} -with {-relief solid -width 60 -height 30}
        value DISTANCE
        type {screen distance}
        default {}
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border, in place of the border of the style.}
        description {
            The width of the border around the widget. An empty value uses the border of the style. The border adds to the size that the children need. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            ttk::frame .tfbw -borderwidth 3 -relief sunken
            ttk::label .tfbw.l -text Hi
            pack .tfbw.l
            update
            expr {[winfo reqwidth .tfbw] - [winfo reqwidth .tfbw.l]}
        } 6
        error {ttk::frame .tfbw2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::frame .tfbw2 -borderwidth x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TFrame`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::frame .tfcl -class Fancy
            winfo class .tfcl
        } Fancy
        example {
            ttk::frame .tfcl3
            winfo class .tfcl3
        } TFrame
        error {
            ttk::frame .tfcl2
            .tfcl2 configure -class Other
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
            ttk::frame .tfcu -cursor hand2
            .tfcu cget -cursor
        } hand2
    }
    option -height {
        look {10 24 40} -with {-width 60 -relief solid -borderwidth 1}
        value DISTANCE
        type {screen distance}
        default 0
        dbname height
        dbclass Height
        summary {The height that the widget asks for when no geometry manager sets it from the children.}
        description {
            With children managed by `pack` or `grid`, the children set the size, unless the script turns off the propagation with `pack propagate` or `grid propagate`. A value of 0 or less asks for no height of its own.
        }
        example {
            ttk::frame .tfhe -height 2c
            expr {[winfo reqheight .tfhe] > 50}
        } 1
        error {ttk::frame .tfhe2 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::frame .tfhe2 -height x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -padding {
        value PADDING
        type {list of distances}
        default {}
        dbname padding
        dbclass Pad
        summary {The space between the border and the children, in place of the padding of the style.}
        description {
            A list of 1 to 4 distances: left, top, right, and bottom. One value is the space at each side. A missing third value is the first, and a missing fourth value is the second. With children managed by `pack` or `grid`, the padding adds to the size that they need.
        }
        noerrors {ztk stores each value at `configure`, as Tk 8.6.16 does.}
        example {
            ttk::frame .tfpa -padding 10
            ttk::label .tfpa.l -text Hi
            pack .tfpa.l
            update
            expr {[winfo reqwidth .tfpa] - [winfo reqwidth .tfpa.l]}
        } 20
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-borderwidth 4 -width 60 -height 30}
        value RELIEF
        type relief
        default {}
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. The border shows only with a `-borderwidth` above 0. An empty value uses the relief of the style.
        }
        values {flat groove raised ridge solid sunken}
        example {
            ttk::frame .tfre -relief groove -borderwidth 2
            .tfre cget -relief
        } groove
        error {ttk::frame .tfre2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy} -tcl 8.6
        error {ttk::frame .tfre2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, sunken, or ""} {TCL LOOKUP INDEX relief bumpy} -tcl 9.1
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TFrame` or a style of the script such as `Accent.TFrame`.}
        description {
            An empty value uses the style `TFrame`. A style name of the script ends with the name of the base style, such as `Accent.TFrame`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TFrame -foreground white
            ttk::frame .tfsy -style Accent.TFrame
            .tfsy cget -style
        } Accent.TFrame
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
            ttk::frame .tftf -takefocus 1
            .tftf cget -takefocus
        } 1
    }
    option -width {
        look {20 60 100} -with {-height 24 -relief solid -borderwidth 1}
        value DISTANCE
        type {screen distance}
        default 0
        dbname width
        dbclass Width
        summary {The width that the widget asks for when no geometry manager sets it from the children.}
        description {
            With children managed by `pack` or `grid`, the children set the size, unless the script turns off the propagation with `pack propagate` or `grid propagate`. A value of 0 or less asks for no width of its own.
        }
        example {
            ttk::frame .tfwi -width 100 -height 50
            list [winfo reqwidth .tfwi] [winfo reqheight .tfwi]
        } {100 50}
        error {ttk::frame .tfwi2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::frame .tfwi2 -width x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::frame instate}}
        example {
            ttk::frame .tfsx
            .tfsx state {disabled}
        } !disabled
        example {
            ttk::frame .tfsx2
            .tfsx2 state {disabled invalid}
            .tfsx2 instate {disabled invalid}
        } 1
        example {
            ttk::frame .tfsx3
            set undo [.tfsx3 state readonly]
            .tfsx3 state $undo
            .tfsx3 instate readonly
        } 0
        error {ttk::frame .tfsx4; .tfsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::frame .tfsx5; .tfsx5 state a b} {wrong # args: should be ".tfsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::frame state}}
        example {
            ttk::frame .tfis
            .tfis state disabled
            list [.tfis instate disabled] [.tfis instate !disabled]
        } {1 0}
        example {
            ttk::frame .tfis2
            .tfis2 instate !disabled {list ok}
        } ok
        error {ttk::frame .tfis3; .tfis3 instate} {wrong # args: should be ".tfis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::frame .tfis4; .tfis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `border`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::frame state}}
        example {
            ttk::frame .tfid
            .tfid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::frame .tfid2; .tfid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::frame .tfid3; .tfid3 identify 1} {wrong # args: should be ".tfid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::frame configure}}
        example {
            ttk::frame .tfcg -cursor hand2
            .tfcg cget -cursor
        } hand2
        error {ttk::frame .tfcg3; .tfcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::frame .tfcg4; .tfcg4 cget} {wrong # args: should be ".tfcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::frame cget}}
        example {
            ttk::frame .tfcf -cursor hand2
            .tfcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::frame .tfcf3
            llength [.tfcf3 configure]
        } 9
        error {ttk::frame .tfcf4; .tfcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::frame .tfcf5; .tfcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
