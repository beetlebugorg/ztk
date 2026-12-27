# The widget reference: panedwindow. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command panedwindow {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {panedwindow PATHNAME ?OPTION VALUE ...?}
    summary {Makes a panedwindow: a row or a column of panes with sashes that the user drags to change their sizes.}
    description {
        Makes a panedwindow widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. `add` puts other widgets into the panedwindow as panes. A sash is between each two panes, and a drag of a sash moves the space from one pane to the other. `-orient` puts the panes side by side or one above the other.

        A panedwindow is a geometry manager for its panes: a widget in a pane must not be managed by `pack`, `grid`, or `place` too. Each pane has options of its own, which `add` and `paneconfigure` set:

        - `-after WIDGET` and `-before WIDGET`: the place of the pane in the order of the panes.
        - `-width DISTANCE` and `-height DISTANCE`: the size of the pane. An empty value uses the size that the widget asks for.
        - `-minsize DISTANCE`: the smallest size of the pane along the `-orient` direction.
        - `-padx DISTANCE` and `-pady DISTANCE`: the space around the widget in its pane.
        - `-sticky STYLE`: the sides of the pane that the widget sticks to, a string of `n`, `e`, `s`, and `w`.
        - `-stretch WHEN`: which panes get the extra space: `always`, `first`, `last`, `middle`, or `never`.
        - `-hide BOOLEAN`: a hidden pane has no space and no sash.

        The parent of PATHNAME must exist, and PATHNAME must not. A panedwindow is a `Panedwindow` in CSS and for the option database.
    }
    returns {PATHNAME.}
    difference {A panedwindow that is smaller than its panes, with no pane that can stretch, cuts the last pane at its end.}
    difference {Over a sash, the pointer shape changes with no change of `-cursor`.}
    difference {Some errors of a widget command still have the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TK PANEDWINDOW UNMANAGED` or `TCL WRONGARGS`.}
    difference {`-proxybackground`, `-proxyborderwidth`, `-proxyrelief`, and `-sashrelief` are stored with no effect. The theme draws the sashes.}
    see {frame {panedwindow add} {panedwindow paneconfigure} {panedwindow configure}}
    example {
        panedwindow .split
        text .split.left -width 20
        text .split.right -width 40
        .split add .split.left .split.right
        .split panes
    } {.split.left .split.right}
    example {
        panedwindow .stack -orient vertical
        label .stack.top -text Top
        .stack add .stack.top -minsize 50
        .stack panecget .stack.top -minsize
    } 50
    example {winfo class [panedwindow .go]} Panedwindow
    error {panedwindow .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        panedwindow .twice
        panedwindow .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {panedwindow .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {panedwindow} {wrong # args: should be "panedwindow pathName ?-option value ...?"} {TCL WRONGARGS}
    option -background {
        look {#fde68a #bfdbfe} -with {-width 160 -height 60 -sashwidth 8}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the panedwindow.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            panedwindow .background -background {#336699}
            .background cget -background
        } {#336699}
        error {panedwindow .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        look {0 1 4} -with {-width 160 -height 60 -relief solid}
        value DISTANCE
        type {screen distance}
        default 1
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the panedwindow.}
        description {
            The width of the border around the panedwindow. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            panedwindow .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {panedwindow .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {panedwindow .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the panedwindow.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            panedwindow .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {panedwindow .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -handlepad {
        value DISTANCE
        type {screen distance}
        default 8
        dbname handlePad
        dbclass HandlePad
        summary {The distance of the handle from the start of its sash.}
        description {
            With `-showhandle`, the handle of each sash is this distance from the top of a vertical sash or the left end of a horizontal sash.
        }
        example {
            panedwindow .handlepad -handlepad 4
            .handlepad cget -handlepad
        } 4
        error {panedwindow .handlepad2 -handlepad x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {panedwindow .handlepad2 -handlepad x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -handlesize {
        look {8 16} -with {-width 160 -height 60 -showhandle 1}
        value DISTANCE
        type {screen distance}
        default 8
        dbname handleSize
        dbclass HandleSize
        summary {The size of the square handle of each sash.}
        description {
            With `-showhandle`, the panedwindow draws a square of this side on each sash.
        }
        example {
            panedwindow .handlesize -handlesize 4
            .handlesize cget -handlesize
        } 4
        error {panedwindow .handlesize2 -handlesize x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {panedwindow .handlesize2 -handlesize x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -height {
        look {40 80} -with {-width 160}
        value DISTANCE
        type {screen distance}
        default {}
        dbname height
        dbclass Height
        summary {The height that the panedwindow asks for.}
        description {
            An empty value, the default, asks for the height of the panes and the sashes.
        }
        example {
            panedwindow .height -height 4
            .height cget -height
        } 4
        error {panedwindow .height2 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {panedwindow .height2 -height x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -opaqueresize {
        value BOOLEAN
        type boolean
        default 1
        dbname opaqueResize
        dbclass OpaqueResize
        summary {Whether the panes change their size during a drag of a sash.}
        description {
            With a true value, the panes change their size at each move of a drag. With a false value, the panedwindow shows a proxy line during the drag, and the panes change their size at the release.
        }
        example {
            panedwindow .opaqueresize -opaqueresize 0
            .opaqueresize cget -opaqueresize
        } 0
        error {panedwindow .opaqueresize2 -opaqueresize maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -orient {
        look {horizontal vertical} -with {-width 160 -height 60}
        value WORD
        type orient
        default horizontal
        dbname orient
        dbclass Orient
        summary {The direction of the panes: horizontal or vertical.}
        description {
            `horizontal` puts the panes side by side, from left to right, and `vertical` puts them from top to bottom.
        }
        values {horizontal vertical}
        example {
            panedwindow .orient -orient vertical
            .orient cget -orient
        } vertical
        error {panedwindow .orient2 -orient bogus} {bad orient "bogus": must be horizontal or vertical} {TCL LOOKUP INDEX orient bogus}
    }
    option -proxybackground {
        value COLOR
        type color
        default {}
        dbname proxyBackground
        dbclass ProxyBackground
        summary {The color of the proxy line of a drag.}
        description {
            In Tk, the proxy line of `-opaqueresize 0` has this color. ztk stores the value with no effect.
        }
        example {
            panedwindow .proxybackground -proxybackground {#336699}
            .proxybackground cget -proxybackground
        } {#336699}
        error {panedwindow .proxybackground2 -proxybackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -proxyborderwidth {
        value DISTANCE
        type {screen distance}
        default 2
        dbname proxyBorderWidth
        dbclass ProxyBorderWidth
        summary {The width of the border of the proxy line.}
        description {
            In Tk, the proxy line has a 3-D border of this width. ztk stores the value with no effect.
        }
        example {
            panedwindow .proxyborderwidth -proxyborderwidth 4
            .proxyborderwidth cget -proxyborderwidth
        } 4
        error {panedwindow .proxyborderwidth2 -proxyborderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {panedwindow .proxyborderwidth2 -proxyborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -proxyrelief {
        value RELIEF
        type relief
        default flat
        dbname proxyRelief
        dbclass Relief
        summary {The relief of the proxy line.}
        description {
            In Tk, the proxy line has this 3-D look. ztk stores the value with no effect.
        }
        values {flat groove raised ridge solid sunken}
        example {
            panedwindow .proxyrelief -proxyrelief groove
            .proxyrelief cget -proxyrelief
        } groove
        error {panedwindow .proxyrelief2 -proxyrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy} -tcl 8.6
        error {panedwindow .proxyrelief2 -proxyrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, sunken, or ""} {TCL LOOKUP INDEX relief bumpy} -tcl 9.1
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-width 160 -height 60 -borderwidth 4}
        value RELIEF
        type relief
        default flat
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. The theme draws the border, and the CSS of the theme can give a relief its own look with `border-style`.
        }
        values {flat groove raised ridge solid sunken}
        example {
            panedwindow .relief -relief groove
            .relief cget -relief
        } groove
        error {panedwindow .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -sashcursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname sashCursor
        dbclass Cursor
        summary {The shape of the pointer over a sash.}
        description {
            An empty value uses a cursor of two arrows along the `-orient` direction.
        }
        example {
            panedwindow .sashcursor -sashcursor hand2
            .sashcursor cget -sashcursor
        } hand2
        noerrors {ztk stores each value with no check. Tk 8.6.16 gives an error for a name that is not a cursor.}
    }
    option -sashpad {
        look {0 8} -with {-width 160 -height 60}
        value DISTANCE
        type {screen distance}
        default 0
        dbname sashPad
        dbclass SashPad
        summary {The space at each side of a sash.}
        description {
            The panedwindow leaves this space between a sash and the panes next to it.
        }
        example {
            panedwindow .sashpad -sashpad 4
            .sashpad cget -sashpad
        } 4
        error {panedwindow .sashpad2 -sashpad x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {panedwindow .sashpad2 -sashpad x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -sashrelief {
        value RELIEF
        type relief
        default flat
        dbname sashRelief
        dbclass Relief
        summary {The relief of the sashes.}
        description {
            In Tk, each sash has this 3-D look. ztk stores the value with no effect: the theme draws the sashes.
        }
        values {flat groove raised ridge solid sunken}
        example {
            panedwindow .sashrelief -sashrelief groove
            .sashrelief cget -sashrelief
        } groove
        error {panedwindow .sashrelief2 -sashrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -sashwidth {
        look {2 8 16} -with {-width 160 -height 60}
        value DISTANCE
        type {screen distance}
        default 3
        dbname sashWidth
        dbclass Width
        summary {The width of each sash.}
        description {
            The size of a sash across the `-orient` direction. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            panedwindow .sashwidth -sashwidth 4
            .sashwidth cget -sashwidth
        } 4
        error {panedwindow .sashwidth2 -sashwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {panedwindow .sashwidth2 -sashwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -showhandle {
        look {0 1} -with {-width 160 -height 60}
        value BOOLEAN
        type boolean
        default 0
        dbname showHandle
        dbclass ShowHandle
        summary {Whether each sash has a square handle.}
        description {
            With a true value, the panedwindow draws a handle of `-handlesize` on each sash. A drag of the handle or of the sash moves the sash.
        }
        example {
            panedwindow .showhandle -showhandle 1
            .showhandle cget -showhandle
        } 1
        error {panedwindow .showhandle2 -showhandle maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -width {
        look {100 160} -with {-height 60}
        value DISTANCE
        type {screen distance}
        default {}
        dbname width
        dbclass Width
        summary {The width that the panedwindow asks for.}
        description {
            An empty value, the default, asks for the width of the panes and the sashes.
        }
        example {
            panedwindow .width -width 4
            .width cget -width
        } 4
        error {panedwindow .width2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {panedwindow .width2 -width x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand add {
        synopsis {PATHNAME add WIDGET ?WIDGET ...? ?OPTION VALUE ...?}
        summary {Adds each WIDGET as a pane.}
        description {
            Puts each WIDGET into a new pane, at the end of the panes or at the place of `-after` or `-before`. The options are the options of a pane, as in `paneconfigure`. A WIDGET that is a pane already moves to the new place and gets the new options.
        }
        returns {An empty string.}
        see {{panedwindow forget} {panedwindow paneconfigure}}
        example {
            panedwindow .ad
            label .ad.a -text A
            label .ad.b -text B
            .ad add .ad.b
            .ad add .ad.a -before .ad.b
            .ad panes
        } {.ad.a .ad.b}
        error {panedwindow .ad2; .ad2 add} {wrong # args: should be ".ad2 add widget ?widget ...?"} {TCL WRONGARGS}
        error {panedwindow .ad3; .ad3 add .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand forget {
        synopsis {PATHNAME forget WIDGET ?WIDGET ...?}
        summary {Removes each WIDGET from the panes.}
        description {
            Removes the pane of each WIDGET and unmaps the widget. The widget stays, and a geometry manager can show it again.
        }
        returns {An empty string.}
        see {{panedwindow add}}
        example {
            panedwindow .fo
            label .fo.a -text A
            label .fo.b -text B
            .fo add .fo.a .fo.b
            .fo forget .fo.a
            .fo panes
        } .fo.b
        example {panedwindow .fo2; .fo2 forget .nope} {bad window path name ".nope"} -note {A window that does not exist gives its message as the result, with no error, as in Tk 8.6.16.}
        error {panedwindow .fo3; .fo3 forget} {wrong # args: should be ".fo3 forget widget ?widget ...?"} {TCL WRONGARGS}
    }

    subcommand identify {
        synopsis {PATHNAME identify X Y}
        summary {Gives the sash or the handle at a point.}
        description {
            Gives a list of the index of the sash and the word `sash` or `handle` when the point X,Y is on a sash or on its handle. Gives an empty string for a point on no sash. X and Y are in pixels from the corner of the panedwindow.
        }
        returns {A list of an index and a word, or an empty string.}
        see {{panedwindow sash}}
        example {
            panedwindow .id
            label .id.a -text A
            label .id.b -text B
            .id add .id.a .id.b
            pack .id
            update
            .id identify {*}[.id sash coord 0]
        } {0 sash}
        error {panedwindow .id2; .id2 identify 1} {wrong # args: should be ".id2 identify x y"} {TCL WRONGARGS}
    }

    subcommand panecget {
        synopsis {PATHNAME panecget WIDGET OPTION}
        summary {Gives the value of an option of the pane of WIDGET.}
        description {
            The options of a pane are the options of `paneconfigure`.
        }
        returns {The value of the option.}
        see {{panedwindow paneconfigure}}
        example {
            panedwindow .pg
            label .pg.a -text A
            .pg add .pg.a -sticky ns
            .pg panecget .pg.a -sticky
        } ns
        error {panedwindow .pg2; label .pg2.a; .pg2 panecget .pg2.a -minsize} {not managed by this window} {NONE}
        error {panedwindow .pg3; .pg3 panecget .nope -minsize} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand paneconfigure {
        synopsis {PATHNAME paneconfigure WIDGET ?OPTION? ?VALUE? ?OPTION VALUE ...?}
        summary {Gives or sets the options of the pane of WIDGET.}
        description {
            With no OPTION, gives a list with an entry for each option of the pane. With one OPTION, gives its entry: the option, two empty strings, the default, and the value. With pairs of options and values, sets each option of the pane.

            The options of a pane are `-after`, `-before`, `-height`, `-hide`, `-minsize`, `-padx`, `-pady`, `-sticky`, `-stretch`, and `-width`. The description of the command lists what each one does.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{panedwindow panecget} {panedwindow add}}
        example {
            panedwindow .pf
            label .pf.a -text A
            .pf add .pf.a
            .pf paneconfigure .pf.a -stretch always
            .pf panecget .pf.a -stretch
        } always
        example {
            panedwindow .pf2
            label .pf2.a -text A
            .pf2 add .pf2.a
            llength [.pf2 paneconfigure .pf2.a]
        } 10
        error {panedwindow .pf3; label .pf3.a; .pf3 add .pf3.a; .pf3 paneconfigure .pf3.a -stretch bogus} {bad stretch "bogus": must be always, first, last, middle, or never} {TCL LOOKUP INDEX stretch bogus}
        error {panedwindow .pf4; label .pf4.a; .pf4 add .pf4.a; .pf4 paneconfigure .pf4.a -sticky q} {bad stickyness value "q": must be a string containing zero or more of n, e, s, and w} {TK VALUE STICKY}
        error {panedwindow .pf5; label .pf5.a; .pf5 add .pf5.a; .pf5 paneconfigure .pf5.a -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }

    subcommand panes {
        synopsis {PATHNAME panes}
        summary {Gives the widgets of the panes in their order.}
        description {
            Gives the path name of the widget of each pane, from the first pane to the last. A hidden pane is in the list.
        }
        returns {A list of path names.}
        see {{panedwindow add}}
        example {
            panedwindow .ps
            label .ps.a -text A
            label .ps.b -text B
            .ps add .ps.a .ps.b
            .ps paneconfigure .ps.b -hide 1
            .ps panes
        } {.ps.a .ps.b}
        noerrors {`panes` ignores extra arguments, as in Tk 8.6.16.}
    }

    subcommand proxy {
        synopsis {PATHNAME proxy coord}
        synopsis {PATHNAME proxy forget}
        synopsis {PATHNAME proxy place X Y}
        summary {Shows or hides the proxy line of a drag of a sash.}
        description {
            The bindings show a proxy line at the new place of a sash during a drag with `-opaqueresize 0`.

            - `coord`: gives the x and the y of the proxy line.
            - `forget`: hides the proxy line.
            - `place`: shows the proxy line at X,Y.
        }
        returns {A list of two integers for `coord`, else an empty string.}
        see {{panedwindow sash}}
        example {
            panedwindow .px
            label .px.a -text A
            label .px.b -text B
            .px add .px.a .px.b
            .px proxy place 10 0
            .px proxy forget
        } {}
        error {panedwindow .px2; .px2 proxy bogus} {bad option "bogus": must be coord, forget, or place} {TCL LOOKUP INDEX option bogus}
    }

    subcommand sash {
        synopsis {PATHNAME sash coord INDEX}
        synopsis {PATHNAME sash dragto INDEX X Y}
        synopsis {PATHNAME sash mark INDEX X Y}
        synopsis {PATHNAME sash place INDEX X Y}
        summary {Gives or moves the place of a sash.}
        description {
            INDEX is the number of a sash from 0: the sash after the pane INDEX.

            - `coord`: gives the x and the y of the top left corner of the sash.
            - `mark`: keeps X,Y as the start of a drag.
            - `dragto`: moves the sash by the distance from the mark to X,Y.
            - `place`: moves the sash to X,Y. The sizes of the panes limit the place.
        }
        returns {A list of two integers for `coord`, else an empty string.}
        see {{panedwindow identify}}
        example {
            panedwindow .sa
            label .sa.a -text A
            label .sa.b -text B
            .sa add .sa.a .sa.b
            pack .sa
            update
            llength [.sa sash coord 0]
        } 2
        error {panedwindow .sa2; .sa2 sash coord 0} {invalid sash index} {NONE}
        error {panedwindow .sa3; .sa3 sash bogus} {bad option "bogus": must be coord, dragto, mark, or place} {TCL LOOKUP INDEX option bogus}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the panedwindow.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{panedwindow configure}}
        example {
            panedwindow .cg -orient vertical
            .cg cget -orient
        } vertical
        error {panedwindow .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {panedwindow .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the panedwindow.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{panedwindow cget}}
        example {
            panedwindow .cf -orient vertical
            .cf configure -orient
        } {-orient orient Orient horizontal vertical}
        example {
            panedwindow .cf2
            llength [.cf2 configure]
        } 20
        error {panedwindow .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {panedwindow .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
