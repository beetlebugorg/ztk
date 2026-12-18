# The widget reference: ttk::labelframe. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::labelframe {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::labelframe PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed labelframe: a frame with a border and a title.}
    description {
        Makes a themed labelframe with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The labelframe shows its `-text`, or the widget of `-labelwidget`, on its border. Its children go in it with `pack`, `grid`, or `place`.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the labelframe is `TLabelframe`, the name of its style. In ztk the labelframe uses the code and the CSS rules of the classic `labelframe`.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {A bad `-labelanchor` gives the error of the classic `labelframe`, `bad labelanchor "VALUE": must be ...`. Tk 8.6.16 gives `Bad label anchor specification VALUE`.}
    difference {`-labelwidget` accepts the name of a widget that does not exist. Tk 8.6.16 gives the error `bad window path name`.}
    difference {The requested size differs from Tk 8.6.16. With no children, the labelframe asks for the width of its label. In Tk 8.6.16 it asks for 1 pixel.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    see {ttk::frame ttk::label {ttk::labelframe configure}}
    example {
        ttk::labelframe .account -text Account -padding 8
        ttk::entry .account.name
        pack .account.name
        .account cget -text
    } Account
    example {winfo class [ttk::labelframe .box]} TLabelframe
    error {ttk::labelframe .x -foo a} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        ttk::labelframe .twice
        ttk::labelframe .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::labelframe .no.f} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::labelframe} {wrong # args: should be "ttk::labelframe pathName ?-option value ...?"} {TCL WRONGARGS}
    option -borderwidth {
        value DISTANCE
        type {screen distance}
        default {}
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border, in place of the border of the style.}
        description {
            The width of the border around the widget. An empty value uses the border of the style. With children, a wider border makes a larger widget. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            foreach {w bw} {.tlfbw {} .tlfbw9 9} {
                ttk::labelframe $w -text Title -borderwidth $bw
                ttk::label $w.l -text Hi
                pack $w.l
            }
            update
            expr {[winfo reqwidth .tlfbw9] > [winfo reqwidth .tlfbw]}
        } 1
        error {ttk::labelframe .tlfbw2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::labelframe .tlfbw2 -borderwidth x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TLabelframe`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::labelframe .tlfcl -class Fancy
            winfo class .tlfcl
        } Fancy
        example {
            ttk::labelframe .tlfcl3
            winfo class .tlfcl3
        } TLabelframe
        error {
            ttk::labelframe .tlfcl2
            .tlfcl2 configure -class Other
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
            ttk::labelframe .tlfcu -cursor hand2
            .tlfcu cget -cursor
        } hand2
    }
    option -height {
        look {30 60} -with {-text Name -width 120}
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
            ttk::labelframe .tlfhe -height 2c
            expr {[winfo reqheight .tlfhe] > 50}
        } 1
        error {ttk::labelframe .tlfhe2 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::labelframe .tlfhe2 -height x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -labelanchor {
        look {nw n ne sw s se} -with {-text Name -width 120 -height 50}
        value ANCHOR
        type {label anchor}
        default nw
        dbname labelAnchor
        dbclass LabelAnchor
        summary {The place of the label on the border.}
        description {
            The first letter is the side of the border: `n`, `s`, `e`, or `w`. A second letter puts the label at that end of the side, such as `nw` for the left end of the top side, or `en` for the top end of the right side. One letter puts the label in the middle of that side.
        }
        values {nw n ne en e es se s sw ws w wn}
        example {
            ttk::labelframe .tlfla -text Title -labelanchor s
            .tlfla cget -labelanchor
        } s
        error {ttk::labelframe .tlfla2 -labelanchor bogus} {Bad label anchor specification bogus} {TTK LABEL ANCHOR} -tcl 8.6
        error {ttk::labelframe .tlfla2 -labelanchor bogus} {bad labelanchor "bogus": must be e, en, es, n, ne, nw, s, se, sw, w, wn, or ws} {TCL LOOKUP INDEX labelanchor bogus} -tcl 9.1
    }
    option -labelwidget {
        value WIDGET
        type {widget path}
        default {}
        dbname labelWidget
        dbclass LabelWidget
        summary {A widget to show on the border in place of the text.}
        description {
            The labelframe shows the widget at the place of the label, and the `-text` does not show. The widget is often a `ttk::label` or a `ttk::checkbutton`, a child of the labelframe or of its parent.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::checkbutton .tlflw -text Advanced
            ttk::labelframe .tlflw2 -labelwidget .tlflw
            .tlflw2 cget -labelwidget
        } .tlflw
    }
    option -padding {
        value PADDING
        type {list of distances}
        default {}
        dbname padding
        dbclass Pad
        summary {The space between the border and the children, in place of the padding of the style.}
        description {
            A list of 1 to 4 distances: left, top, right, and bottom. One value is the space at each side. A missing third value is the first, and a missing fourth value is the second. An empty value uses the padding of the style. With children managed by `pack` or `grid`, the padding adds to the size that they need.
        }
        noerrors {ztk stores each value at `configure`, as Tk 8.6.16 does.}
        example {
            foreach {w pad} {.tlfpa {} .tlfpa30 30} {
                ttk::labelframe $w -padding $pad
                ttk::label $w.l -text Hi
                pack $w.l
            }
            update
            expr {[winfo reqwidth .tlfpa30] > [winfo reqwidth .tlfpa]}
        } 1
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-text Name -borderwidth 4 -width 120 -height 50} -note {The modern theme draws each relief but `flat` with the same border.}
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
            ttk::labelframe .tlfre -relief groove -borderwidth 2
            .tlfre cget -relief
        } groove
        error {ttk::labelframe .tlfre2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy} -tcl 8.6
        error {ttk::labelframe .tlfre2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, sunken, or ""} {TCL LOOKUP INDEX relief bumpy} -tcl 9.1
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TLabelframe` or a style of the script such as `Accent.TLabelframe`.}
        description {
            An empty value uses the style `TLabelframe`. A style name of the script ends with the name of the base style, such as `Accent.TLabelframe`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TLabelframe -foreground white
            ttk::labelframe .tlfsy -style Accent.TLabelframe
            .tlfsy cget -style
        } Accent.TLabelframe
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
            ttk::labelframe .tlftf -takefocus 1
            .tlftf cget -takefocus
        } 1
    }
    option -text {
        look {Name {Full name}} -with {-width 120 -height 50}
        value TEXT
        type string
        default {}
        dbname text
        dbclass Text
        summary {The title on the border.}
        description {The text that the labelframe shows at the place of `-labelanchor`. A longer text makes a wider labelframe.}
        noerrors {Each string is a valid text.}
        example {
            ttk::labelframe .tlftx -text Hi
            ttk::labelframe .tlftx2 -text "Hi there everyone"
            pack [ttk::frame .tlftx.f] [ttk::frame .tlftx2.f]
            expr {[winfo reqwidth .tlftx2] > [winfo reqwidth .tlftx]}
        } 1
    }
    option -underline {
        value INDEX
        type integer
        default -1
        dbname underline
        dbclass Underline
        summary {The index of a character of the title to underline, for a keyboard shortcut.}
        description {
            The index from 0 of the character of `-text` to underline. -1 underlines no character. The script binds the key itself.
        }
        example {
            ttk::labelframe .tlfun -text Account -underline 0
            .tlfun cget -underline
        } 0
        error {ttk::labelframe .tlfun2 -underline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::labelframe .tlfun2 -underline x} {bad index "x": must be integer?[+-]integer?, end?[+-]integer?, or ""} NONE -tcl 9.1
    }
    option -width {
        look {60 120} -with {-text Name -height 50}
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
            ttk::labelframe .tlfwi -width 100 -height 50
            list [winfo reqwidth .tlfwi] [winfo reqheight .tlfwi]
        } {100 50}
        error {ttk::labelframe .tlfwi2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::labelframe .tlfwi2 -width x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::labelframe instate}}
        example {
            ttk::labelframe .tlfsx
            .tlfsx state {disabled}
        } !disabled
        example {
            ttk::labelframe .tlfsx2
            .tlfsx2 state {disabled invalid}
            .tlfsx2 instate {disabled invalid}
        } 1
        example {
            ttk::labelframe .tlfsx3
            set undo [.tlfsx3 state readonly]
            .tlfsx3 state $undo
            .tlfsx3 instate readonly
        } 0
        error {ttk::labelframe .tlfsx4; .tlfsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::labelframe .tlfsx5; .tlfsx5 state a b} {wrong # args: should be ".tlfsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::labelframe state}}
        example {
            ttk::labelframe .tlfis
            .tlfis state disabled
            list [.tlfis instate disabled] [.tlfis instate !disabled]
        } {1 0}
        example {
            ttk::labelframe .tlfis2
            .tlfis2 instate !disabled {list ok}
        } ok
        error {ttk::labelframe .tlfis3; .tlfis3 instate} {wrong # args: should be ".tlfis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::labelframe .tlfis4; .tlfis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `border`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::labelframe state}}
        example {
            ttk::labelframe .tlfid
            .tlfid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::labelframe .tlfid2; .tlfid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::labelframe .tlfid3; .tlfid3 identify 1} {wrong # args: should be ".tlfid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::labelframe configure}}
        example {
            ttk::labelframe .tlfcg -cursor hand2
            .tlfcg cget -cursor
        } hand2
        error {ttk::labelframe .tlfcg3; .tlfcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::labelframe .tlfcg4; .tlfcg4 cget} {wrong # args: should be ".tlfcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::labelframe cget}}
        example {
            ttk::labelframe .tlfcf -cursor hand2
            .tlfcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::labelframe .tlfcf3
            llength [.tlfcf3 configure]
        } 13
        error {ttk::labelframe .tlfcf4; .tlfcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::labelframe .tlfcf5; .tlfcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
