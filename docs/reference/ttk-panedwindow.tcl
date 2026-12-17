# The widget reference: ttk::panedwindow. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::panedwindow {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::panedwindow PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed paned window: panes in a row or a column, with sashes that the user drags to resize them.}
    description {
        Makes a themed paned window with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. Each pane is a widget that `add` or `insert` puts in the paned window. The paned window is the geometry manager of its panes. A sash between two panes moves with a drag, or with `sashpos`.

        When the paned window gets more or less room, the panes share the change in the ratio of their `-weight`. A pane with the weight 0 keeps its size. A pane is named by an index from 0, by `end`, or by its path.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the paned window is `TPanedwindow`, the name of its style.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    difference {The errors of the widget commands, such as a bad pane or a wrong count of arguments, have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK SLAVE INDEX` or `TCL WRONGARGS`. The error of an integer has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {`configure -orient` after creation changes the option. In Tk 8.6.16 the option is read-only after creation.}
    difference {A negative `-weight` of a pane is accepted. Tk 8.6.16 gives the error `-weight must be nonnegative`.}
    difference {`identify element` gives `hsash` for the sash of a horizontal paned window. Tk 8.6.16 gives `vsash`, the name of a vertical sash between panes side by side.}
    difference {The requested size has its value at once after `add`. Tk 8.6.16 computes it at idle time, so it gives 1 before `update`.}
    see {ttk::frame ttk::notebook {ttk::panedwindow add} {ttk::panedwindow sashpos}}
    example {
        ttk::panedwindow .split -orient horizontal
        ttk::frame .split.tree -width 100 -height 50
        ttk::frame .split.view -width 100 -height 50
        .split add .split.tree
        .split add .split.view -weight 1
        .split panes
    } {.split.tree .split.view}
    example {winfo class [ttk::panedwindow .panes]} TPanedwindow
    error {ttk::panedwindow .x -sashwidth 4} {unknown option "-sashwidth"} {TK LOOKUP OPTION -sashwidth} -note {The style sets the size of a sash. The classic `panedwindow` has `-sashwidth`.}
    error {
        ttk::panedwindow .twice
        ttk::panedwindow .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::panedwindow .no.p} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::panedwindow} {wrong # args: should be "ttk::panedwindow pathName ?-option value ...?"} {TCL WRONGARGS}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TPanedwindow`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::panedwindow .tpwcl -class Fancy
            winfo class .tpwcl
        } Fancy
        example {
            ttk::panedwindow .tpwcl3
            winfo class .tpwcl3
        } TPanedwindow
        error {
            ttk::panedwindow .tpwcl2
            .tpwcl2 configure -class Other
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
            ttk::panedwindow .tpwcu -cursor hand2
            .tpwcu cget -cursor
        } hand2
    }
    option -height {
        look {40 80} -with {-width 160}
        value DISTANCE
        type {screen distance}
        default 0
        dbname height
        dbclass Height
        summary {The height that the paned window asks for, in place of the height of its panes.}
        description {A value above 0 sets the requested height. 0 asks for the height that the panes need.}
        example {
            ttk::panedwindow .tpwhe -height 100
            winfo reqheight .tpwhe
        } 100
        error {ttk::panedwindow .tpwhe2 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::panedwindow .tpwhe2 -height x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -orient {
        look {horizontal vertical} -with {-width 160 -height 60}
        value ORIENT
        type orientation
        default vertical
        dbname orient
        dbclass Orient
        summary {The direction of the row of panes: `vertical` or `horizontal`.}
        description {A vertical paned window puts its panes from top to bottom, with horizontal sashes. A horizontal paned window puts its panes from left to right.}
        values {horizontal vertical}
        example {
            ttk::panedwindow .tpwor
            .tpwor cget -orient
        } vertical
        error {ttk::panedwindow .tpwor2 -orient bogus} {bad orient "bogus": must be horizontal or vertical} {TCL LOOKUP INDEX orient bogus}
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TPanedwindow` or a style of the script such as `Accent.TPanedwindow`.}
        description {
            An empty value uses the style `TPanedwindow`. A style name of the script ends with the name of the base style, such as `Accent.TPanedwindow`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TPanedwindow -foreground white
            ttk::panedwindow .tpwsy -style Accent.TPanedwindow
            .tpwsy cget -style
        } Accent.TPanedwindow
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
            ttk::panedwindow .tpwtf -takefocus 1
            .tpwtf cget -takefocus
        } 1
    }
    option -width {
        look {100 160} -with {-height 60}
        value DISTANCE
        type {screen distance}
        default 0
        dbname width
        dbclass Width
        summary {The width that the paned window asks for, in place of the width of its panes.}
        description {A value above 0 sets the requested width. 0 asks for the width that the panes need.}
        example {
            ttk::panedwindow .tpwwi -width 200
            winfo reqwidth .tpwwi
        } 200
        error {ttk::panedwindow .tpwwi2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::panedwindow .tpwwi2 -width x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand add {
        synopsis {PATHNAME add PANE ?-weight WEIGHT?}
        summary {Adds a pane at the end, or sets the options of a pane.}
        description {
            PANE is a widget, a child of the paned window or of its parent. The paned window puts it after the last pane, with a sash before it. For a pane that is already in the paned window, `add` sets its options. `-weight` is the share of the pane in a change of the size.
        }
        returns {An empty string.}
        see {{ttk::panedwindow insert} {ttk::panedwindow pane}}
        example {
            ttk::panedwindow .tpwad
            ttk::frame .tpwad.a
            .tpwad add .tpwad.a -weight 2
            .tpwad pane .tpwad.a -weight
        } 2
        error {ttk::panedwindow .tpwad2; .tpwad2 add .nosuch} {bad window path name ".nosuch"} {TK LOOKUP WINDOW .nosuch}
        error {ttk::panedwindow .tpwad3; .tpwad3 add} {wrong # args: should be ".tpwad3 add window"} {TCL WRONGARGS}
        option -weight {
            type {integer}
            summary {Sets the share of the pane in a change of the size.}
        }
    }
    subcommand insert {
        synopsis {PATHNAME insert POSITION PANE ?-weight WEIGHT?}
        summary {Puts a pane at a place in the row of panes.}
        description {Puts PANE before the pane at POSITION, an index or `end`. A pane that is already in the paned window moves to that place.}
        returns {An empty string.}
        see {{ttk::panedwindow add}}
        example {
            ttk::panedwindow .tpwin
            foreach n {a b c} {ttk::frame .tpwin.$n}
            .tpwin add .tpwin.a
            .tpwin add .tpwin.b
            .tpwin insert 0 .tpwin.c
            .tpwin panes
        } {.tpwin.c .tpwin.a .tpwin.b}
        error {ttk::panedwindow .tpwin2; ttk::frame .tpwin2.a; .tpwin2 insert 9 .tpwin2.a} {Slave index 9 out of bounds} {TTK SLAVE INDEX} -tcl 8.6
        error {ttk::panedwindow .tpwin2; ttk::frame .tpwin2.a; .tpwin2 insert 9 .tpwin2.a} {Managed window index "9" out of bounds} {TTK MANAGED INDEX} -tcl 9.1
        option -weight {
            type {integer}
            summary {Sets the share of the pane in a change of the size.}
        }
    }
    subcommand forget {
        synopsis {PATHNAME forget PANE}
        summary {Removes a pane from the paned window.}
        description {Removes the pane and unmaps it. The widget of the pane stays.}
        returns {An empty string.}
        see {{ttk::panedwindow add}}
        example {
            ttk::panedwindow .tpwfo
            foreach n {a b} {ttk::frame .tpwfo.$n; .tpwfo add .tpwfo.$n}
            .tpwfo forget .tpwfo.a
            .tpwfo panes
        } .tpwfo.b
        error {ttk::panedwindow .tpwfo2; .tpwfo2 forget 9} {Slave index 9 out of bounds} {TTK SLAVE INDEX} -tcl 8.6
        error {ttk::panedwindow .tpwfo2; .tpwfo2 forget 9} {Managed window index "9" out of bounds} {TTK MANAGED INDEX} -tcl 9.1
    }
    subcommand pane {
        synopsis {PATHNAME pane PANE}
        synopsis {PATHNAME pane PANE -weight}
        synopsis {PATHNAME pane PANE -weight WEIGHT}
        summary {Gives or sets the options of a pane.}
        description {With no option, gives the options of the pane and their values. With `-weight`, gives the weight. With a value, sets the weight. The only pane option is `-weight`.}
        returns {A list of options and values, a value, or an empty string.}
        see {{ttk::panedwindow add}}
        example {
            ttk::panedwindow .tpwpa
            ttk::frame .tpwpa.a
            .tpwpa add .tpwpa.a
            .tpwpa pane 0 -weight 3
            .tpwpa pane 0
        } {-weight 3}
        error {ttk::panedwindow .tpwpa2; ttk::frame .tpwpa2.a; .tpwpa2 add .tpwpa2.a; .tpwpa2 pane 0 -weight x} {expected integer but got "x"} {TCL VALUE NUMBER}
        error {ttk::panedwindow .tpwpa3; ttk::frame .tpwpa3.a; .tpwpa3 add .tpwpa3.a; .tpwpa3 pane 0 -bogus 1} {unknown option "-bogus"} NONE
    }
    subcommand panes {
        synopsis {PATHNAME panes}
        summary {Gives the panes in their order.}
        description {Gives the path of each pane, from the first to the last.}
        returns {A list of paths.}
        see {{ttk::panedwindow add}}
        example {
            ttk::panedwindow .tpwps
            foreach n {a b} {ttk::frame .tpwps.$n; .tpwps add .tpwps.$n}
            .tpwps panes
        } {.tpwps.a .tpwps.b}
        error {ttk::panedwindow .tpwps2; .tpwps2 panes x} {wrong # args: should be ".tpwps2 panes "} {TCL WRONGARGS}
    }
    subcommand sashpos {
        synopsis {PATHNAME sashpos INDEX ?POSITION?}
        summary {Gives or sets the place of a sash.}
        description {
            The sash INDEX is between the pane INDEX and the next pane. With no POSITION, gives the place of the sash in pixels from the left or the top edge. With POSITION, moves the sash there, kept between the sashes next to it, and gives the new place.
        }
        returns {The place of the sash in pixels.}
        see {{ttk::panedwindow pane}}
        example {
            ttk::panedwindow .tpwsp -orient horizontal
            foreach n {a b} {ttk::frame .tpwsp.$n -width 100 -height 50; .tpwsp add .tpwsp.$n}
            pack .tpwsp
            update
            .tpwsp sashpos 0 50
            .tpwsp sashpos 0
        } 50
        error {ttk::panedwindow .tpwsp2; .tpwsp2 sashpos 5} {sash index 5 out of range} {TTK PANE SASH_INDEX}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element|sash? X Y}
        summary {Gives the sash or the element at a point.}
        description {
            With `sash` or no word, gives the index of the sash at the pixel X and Y, or an empty string. With `element`, gives the name of the element at the point, such as `hsash`.
        }
        returns {A sash index, an element name, or an empty string.}
        see {{ttk::panedwindow sashpos}}
        example {
            ttk::panedwindow .tpwid -orient horizontal
            foreach n {a b} {ttk::frame .tpwid.$n -width 100 -height 50; .tpwid add .tpwid.$n}
            pack .tpwid
            update
            set x [expr {[.tpwid sashpos 0] + 1}]
            list [.tpwid identify $x 5] [.tpwid identify 5 5]
        } {0 {}}
        error {ttk::panedwindow .tpwid2; .tpwid2 identify foo 1 1} {bad option "foo": must be element or sash} {TCL LOOKUP INDEX option foo}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::panedwindow instate}}
        example {
            ttk::panedwindow .tpwsx
            .tpwsx state {disabled}
        } !disabled
        example {
            ttk::panedwindow .tpwsx2
            .tpwsx2 state {disabled invalid}
            .tpwsx2 instate {disabled invalid}
        } 1
        example {
            ttk::panedwindow .tpwsx3
            set undo [.tpwsx3 state readonly]
            .tpwsx3 state $undo
            .tpwsx3 instate readonly
        } 0
        error {ttk::panedwindow .tpwsx4; .tpwsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::panedwindow .tpwsx5; .tpwsx5 state a b} {wrong # args: should be ".tpwsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::panedwindow state}}
        example {
            ttk::panedwindow .tpwis
            .tpwis state disabled
            list [.tpwis instate disabled] [.tpwis instate !disabled]
        } {1 0}
        example {
            ttk::panedwindow .tpwis2
            .tpwis2 instate !disabled {list ok}
        } ok
        error {ttk::panedwindow .tpwis3; .tpwis3 instate} {wrong # args: should be ".tpwis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::panedwindow .tpwis4; .tpwis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::panedwindow configure}}
        example {
            ttk::panedwindow .tpwcg -cursor hand2
            .tpwcg cget -cursor
        } hand2
        error {ttk::panedwindow .tpwcg3; .tpwcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::panedwindow .tpwcg4; .tpwcg4 cget} {wrong # args: should be ".tpwcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::panedwindow cget}}
        example {
            ttk::panedwindow .tpwcf -cursor hand2
            .tpwcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::panedwindow .tpwcf3
            llength [.tpwcf3 configure]
        } 7
        error {ttk::panedwindow .tpwcf4; .tpwcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::panedwindow .tpwcf5; .tpwcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
