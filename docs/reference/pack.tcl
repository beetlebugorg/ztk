# The reference of the geometry manager pack. The format is the format
# of ztcl (docs/dev/reference-format.md in the ztcl repository).

command pack {
    area geometry
    kind command
    since 1.0.0-beta.1
    synopsis {pack WINDOW ?WINDOW ...? ?OPTION VALUE ...?}
    synopsis {pack SUBCOMMAND ?ARG ...?}
    summary {Puts widgets in a container in order, each one against a side of the space that is left.}
    description {
        The geometry manager `pack` keeps a list of widgets for each container. The layout goes through the list in order. Each widget gets a parcel at one side of the free space of the container, and the free space gets smaller. A widget at the top or the bottom gets the full width of the free space. A widget at the left or the right gets the full height.

        A first word that starts with a dot is the same as `pack configure`. The container is the parent of the widget, or the value of `-in`. By default the container changes its requested size to the size that its list needs. `pack propagate` turns this off.

        A toplevel cannot be packed. A widget has one geometry manager at a time. `pack` on a widget of `grid` or `place` makes `pack` its manager. A destroyed widget leaves the list.
    }
    see {{pack configure} {pack forget} {pack info} {pack propagate} {pack append} grid place winfo label button}
    difference {Some errors of `pack` still have the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TK PACK NOT_PACKED` or `TK GEOMETRY TOPLEVEL`.}
    difference {A distance such as `1c` can give a pixel count that differs by one from Tk, because the count of pixels for each centimeter differs.}
    example {
        frame .row
        frame .row.a -width 30 -height 20
        frame .row.b -width 30 -height 20
        pack .row.a .row.b -side left
        pack .row
        update
        list [winfo x .row.b] [winfo reqwidth .row] [winfo reqheight .row]
    } {30 60 20} -note {The second frame is at the right of the first, and the container is as large as its list.}
    example {
        frame .col
        button .col.ok -text OK
        pack .col.ok
        winfo manager .col.ok
    } pack
    error {pack} {wrong # args: should be "pack option arg ?arg ...?"} {TCL WRONGARGS}
    error {pack bogus .x} {bad option "bogus": must be configure, content, forget, info, propagate, or slaves} {TCL LOOKUP INDEX option bogus} -tcl 8.6
    error {pack bogus .x} {bad option "bogus": must be configure, content, forget, info, or propagate} {TCL LOOKUP INDEX option bogus} -tcl 9.1
    error {pack .} {can't pack ".": it's a top-level window} {TK GEOMETRY TOPLEVEL}
    error {
        frame .p1
        frame .p2
        pack .p1 -in .p2.no
    } {bad window path name ".p2.no"} {TK LOOKUP WINDOW .p2.no}

    option -after {
        value WINDOW
        type {window name}
        default {}
        summary {Puts the widgets after WINDOW in the list of its container.}
        description {
            WINDOW must be packed. The widgets go into the list of the container of WINDOW, after it, in the order of the call. The container of WINDOW is the container of the widgets, unless `-in` names another one.
        }
        example {
            frame .af
            frame .af.a
            frame .af.b
            frame .af.c
            pack .af.a .af.b
            pack .af.c -after .af.a
            pack slaves .af
        } {.af.a .af.c .af.b}
        error {
            frame .af2
            frame .af3
            pack .af2 -after .af3
        } {window ".af3" isn't packed} {TK PACK NOT_PACKED}
    }
    option -anchor {
        value ANCHOR
        type anchor
        default center
        summary {The place of a widget in a parcel larger than the widget.}
        description {
            When the parcel is larger than the widget and `-fill` does not stretch the widget, the anchor puts the widget at that side or corner of the parcel. `center` puts it in the middle.
        }
        values {n ne e se s sw w nw center}
        example {
            frame .an -width 200 -height 100
            pack propagate .an 0
            pack .an
            frame .an.a -width 20 -height 20
            pack .an.a -anchor w
            update
            list [winfo x .an.a] [winfo y .an.a]
        } {0 0} -note {The parcel of a widget at the top is as wide as the container, so `w` moves the widget to the left edge.}
        error {
            frame .an2
            pack .an2 -anchor middle
        } {bad anchor "middle": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor middle}
    }
    option -before {
        value WINDOW
        type {window name}
        default {}
        summary {Puts the widgets before WINDOW in the list of its container.}
        description {
            WINDOW must be packed. The widgets go into the list of the container of WINDOW, before it, in the order of the call.
        }
        example {
            frame .bf
            frame .bf.a
            frame .bf.b
            pack .bf.a
            pack .bf.b -before .bf.a
            pack slaves .bf
        } {.bf.b .bf.a}
        error {
            frame .bf2
            pack .bf2 -before .bf.none
        } {bad window path name ".bf.none"} {TK LOOKUP WINDOW .bf.none}
    }
    option -expand {
        value BOOLEAN
        type boolean
        default 0
        summary {Gives the parcel of the widget a share of the extra space of the container.}
        description {
            When the container is larger than its list needs, each widget with `-expand 1` gets an equal share of the extra space in its parcel. The widget itself stays at its size, unless `-fill` stretches it.
        }
        example {
            frame .ex -width 200 -height 100
            pack propagate .ex 0
            pack .ex
            frame .ex.a -width 20 -height 20
            pack .ex.a -expand 1
            update
            list [winfo x .ex.a] [winfo y .ex.a]
        } {90 40} -note {The parcel has all the space of the container, and the widget is at its center.}
        error {
            frame .ex2
            pack .ex2 -expand maybe
        } {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -fill {
        value STYLE
        type {fill style}
        default none
        summary {Stretches the widget to the width, the height, or both of its parcel.}
        description {
            `x` makes the widget as wide as its parcel, `y` makes it as tall, and `both` does the two. `none` keeps the requested size of the widget. The internal padding `-ipadx` and `-ipady` is part of the requested size, and the external padding stays free.
        }
        values {none x y both}
        example {
            frame .fi -width 200 -height 100
            pack propagate .fi 0
            pack .fi
            frame .fi.a -width 20 -height 10
            pack .fi.a -fill x
            update
            winfo width .fi.a
        } 200
        error {
            frame .fi2
            pack .fi2 -fill all
        } {bad fill style "all": must be none, x, y, or both} {TK VALUE FILL}
    }
    option -in {
        value CONTAINER
        type {window name}
        default {}
        summary {The container of the widgets, in place of their parent.}
        description {
            CONTAINER must be the parent of the widget or a descendant of that parent. It cannot be the widget itself, or a widget inside the widget.
        }
        example {
            frame .in1
            frame .in2
            pack .in2 -in .in1
            pack slaves .in1
        } .in2
        error {
            frame .in3
            pack .in3 -in .in3
        } {can't pack .in3 inside itself} NONE -tcl 8.6
        error {
            frame .in3n
            pack .in3n -in .in3n
        } {can't pack ".in3n" inside itself} NONE -tcl 9.1
        error {
            frame .in4
            frame .in5
            frame .in5.x
            pack .in4.no -in .in5.x
        } {bad window path name ".in4.no"} {TK LOOKUP WINDOW .in4.no}
        error {
            frame .in6
            frame .in7
            button .in7.b
            pack .in7.b -in .in6
        } {can't pack .in7.b inside .in6} NONE -tcl 8.6
        error {
            frame .in6n
            frame .in7n
            button .in7n.bn
            pack .in7n.bn -in .in6n
        } {can't pack ".in7n.bn" inside ".in6n"} NONE -tcl 9.1
    }
    option -ipadx {
        value DISTANCE
        type {screen distance}
        default 0
        summary {Space added inside the widget at the left and the right.}
        description {
            The widget gets a width of its requested width plus two times DISTANCE. The value must not be negative.
        }
        example {
            frame .ip
            button .ip.b -text Hi
            pack .ip.b
            pack .ip
            update
            set w [winfo width .ip.b]
            pack .ip.b -ipadx 10
            update
            expr {[winfo width .ip.b] - $w}
        } 20
        error {
            frame .ip2
            pack .ip2 -ipadx -1
        } {bad ipadx value "-1": must be positive screen distance} {TK VALUE PADDING DIST}
    }
    option -ipady {
        value DISTANCE
        type {screen distance}
        default 0
        summary {Space added inside the widget above and below.}
        description {
            The widget gets a height of its requested height plus two times DISTANCE. The value must not be negative.
        }
        example {
            frame .iy
            button .iy.b -text Hi
            pack .iy.b -ipady 4
            lindex [pack info .iy.b] 11
        } 4
        error {
            frame .iy2
            pack .iy2 -ipady x
        } {bad ipady value "x": must be positive screen distance} {TK VALUE PADDING DIST}
    }
    option -padx {
        value PAD
        type {one or two screen distances}
        default 0
        summary {Free space outside the widget at the left and the right.}
        description {
            One distance puts the same space at the two sides. A list of two distances puts the first at the left and the second at the right. The space is part of the parcel and stays empty. The values must not be negative.
        }
        example {
            frame .px
            frame .px.a -width 20 -height 20
            pack .px.a -padx 5
            pack .px
            update
            list [winfo reqwidth .px] [winfo x .px.a]
        } {30 5}
        example {
            frame .px2
            pack .px2 -padx {2 4}
            lindex [pack info .px2] 13
        } {2 4}
        error {
            frame .px3
            pack .px3 -padx -1
        } {bad pad value "-1": must be positive screen distance} {TK VALUE PADDING DIST}
        error {
            frame .px4
            pack .px4 -padx {1 2 3}
        } {wrong number of parts to pad specification} NONE
    }
    option -pady {
        value PAD
        type {one or two screen distances}
        default 0
        summary {Free space outside the widget above and below.}
        description {
            One distance puts the same space above and below. A list of two distances puts the first above and the second below. The values must not be negative.
        }
        example {
            frame .py
            frame .py.a -width 20 -height 20
            pack .py.a -pady {1 3}
            pack .py
            update
            list [winfo reqheight .py] [winfo y .py.a]
        } {24 1}
        error {
            frame .py2
            pack .py2 -pady x
        } {bad pad value "x": must be positive screen distance} {TK VALUE PADDING DIST}
    }
    option -side {
        value SIDE
        type side
        default top
        summary {The side of the free space where the parcel of the widget goes.}
        description {
            `top` and `bottom` give a parcel with the full width of the free space and the height of the widget. `left` and `right` give a parcel with the full height of the free space and the width of the widget.
        }
        values {top bottom left right}
        example {
            frame .sd
            frame .sd.a -width 30 -height 20
            frame .sd.b -width 30 -height 20
            pack .sd.a .sd.b -side left
            pack .sd
            update
            list [winfo x .sd.a] [winfo x .sd.b]
        } {0 30}
        error {
            frame .sd2
            pack .sd2 -side middle
        } {bad side "middle": must be top, bottom, left, or right} {TCL LOOKUP INDEX side middle} -tcl 8.6
        error {
            frame .sd2
            pack .sd2 -side middle
        } {bad side "middle": must be bottom, left, right, or top} {TCL LOOKUP INDEX side middle} -tcl 9.1
    }

    subcommand configure {
        synopsis {pack configure WINDOW ?WINDOW ...? ?OPTION VALUE ...?}
        summary {Packs the widgets with the options, or changes the options of packed widgets.}
        description {
            Each WINDOW goes into the list of its container, at the end or at the place of `-after` or `-before`. A widget that is already packed keeps its place, unless an option of the call moves it, and keeps each option that the call does not give. An option name can be a unique short form, such as `-sid`.
        }
        returns {An empty string.}
        see {pack {pack info}}
        example {
            frame .cf
            pack configure .cf -side left
            pack configure .cf -fill y
            lrange [pack info .cf] 6 7
        } {-fill y}
        example {
            frame .cf2
            pack .cf2 -sid right
            lindex [pack info .cf2] end
        } right
        error {pack configure} {wrong # args: should be "pack option arg ?arg ...?"} {TCL WRONGARGS}
        error {
            frame .cf3
            pack .cf3 -side
        } {extra option "-side" (option with no value?)} NONE
        error {
            frame .cf4
            pack .cf4 -bogus 1
        } {bad option "-bogus": must be -after, -anchor, -before, -expand, -fill, -in, -ipadx, -ipady, -padx, -pady, or -side} NONE
    }

    subcommand forget {
        synopsis {pack forget WINDOW ?WINDOW ...?}
        summary {Takes widgets out of the list of their container and off the screen.}
        description {
            Each WINDOW leaves the list of its container and is not shown. The widget still exists, and a new `pack` call shows it again. A WINDOW that is not packed is left as it is. When the last WINDOW leaves a container, the container keeps its requested size, as in Tk, and with Tcl 9 it gets the virtual event `<<NoManagedChild>>`.
        }
        returns {An empty string.}
        see {pack {pack configure}}
        example {
            frame .fg
            frame .fg.a
            frame .fg.b
            pack .fg.a .fg.b
            pack forget .fg.a
            list [pack slaves .fg] [winfo exists .fg.a] [winfo manager .fg.a]
        } {.fg.b 1 {}}
        example {
            frame .fg2
            pack forget .fg2
        } {} -note {A widget that is not packed gives no error.}
        example {
            pack forget .fg.none
        } {bad window path name ".fg.none"} -note {A name of no window gives no error, as in Tk, but the result is the message of the last such name.}
        noerrors {A name of no window and a widget that is not packed give no error.}
    }

    subcommand info {
        synopsis {pack info WINDOW}
        summary {Gives the options of a packed widget.}
        description {
            Gives a list of option and value pairs: `-in`, `-anchor`, `-expand`, `-fill`, `-ipadx`, `-ipady`, `-padx`, `-pady`, and `-side`, in that order. `-padx` and `-pady` are one value when the two sides are equal, and a list of two values when they differ.
        }
        returns {A list of options and values.}
        see {pack {pack configure}}
        example {
            frame .if
            frame .if.a
            pack .if.a -side left -fill y -padx {2 4}
            pack info .if.a
        } {-in .if -anchor center -expand 0 -fill y -ipadx 0 -ipady 0 -padx {2 4} -pady 0 -side left}
        error {
            frame .if2
            pack info .if2
        } {window ".if2" isn't packed} {TK PACK NOT_PACKED}
        error {pack info .if3 x} {wrong # args: should be "pack info window"} {TCL WRONGARGS}
    }

    subcommand propagate {
        synopsis {pack propagate CONTAINER ?BOOLEAN?}
        summary {Gives or sets whether a container gets the size that its list needs.}
        description {
            With BOOLEAN 1, the default, the container sets its requested size to the size that its packed widgets need. With 0, the container keeps the requested size of its own options, such as `-width` and `-height` of a frame. With no BOOLEAN, gives the current value.
        }
        returns {The current value, 0 or 1, or an empty string when BOOLEAN is given.}
        see {pack}
        example {
            frame .pr
            pack propagate .pr
        } 1
        example {
            frame .pr2 -width 50 -height 30
            pack propagate .pr2 0
            frame .pr2.big -width 80 -height 80
            pack .pr2.big
            update
            list [winfo reqwidth .pr2] [winfo reqheight .pr2]
        } {50 30}
        error {pack propagate . x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
        error {pack propagate . 0 1} {wrong # args: should be "pack propagate window ?boolean?"} {TCL WRONGARGS}
    }

    subcommand slaves {
        synopsis {pack slaves CONTAINER}
        summary {Gives the packed widgets of a container, in the order of its list.}
        description {
            Gives the names of the widgets in the list of CONTAINER, from the first to the last. A container with no packed widget gives an empty list. `pack content` is the same command.
        }
        returns {A list of widget names.}
        see {{pack content} pack}
        example {
            frame .sl
            frame .sl.a
            frame .sl.b
            pack .sl.b .sl.a
            pack slaves .sl
        } {.sl.b .sl.a}
        example {
            frame .sl2
            pack slaves .sl2
        } {}
        error {pack slaves .sl.none} {bad window path name ".sl.none"} {TK LOOKUP WINDOW .sl.none}
        error {pack slaves .sl x} {wrong # args: should be "pack slaves window"} {TCL WRONGARGS}
    }

    subcommand content {
        synopsis {pack content CONTAINER}
        summary {Gives the packed widgets of a container, in the order of its list.}
        description {
            The same command as `pack slaves`, with the name of Tk 8.7 and later.
        }
        returns {A list of widget names.}
        see {{pack slaves}}
        example {
            frame .ct
            frame .ct.a
            pack .ct.a
            pack content .ct
        } .ct.a
        error {pack content .ct x} {wrong # args: should be "pack content window"} {TCL WRONGARGS}
    }

    subcommand append {
        since 1.0.0-beta.10
        synopsis {pack append CONTAINER WINDOW WORDS ?WINDOW WORDS ...?}
        summary {Packs widgets at the end of the list of a container, with the old syntax of Tk 3.}
        description {
            The old syntax, which Tk 8.6 still has. Each WINDOW goes at the end of the list of CONTAINER, with the options of the list WORDS: a side (`top`, `bottom`, `left`, or `right`, or a prefix of one), `expand`, `fill`, `fillx`, `filly`, `padx N`, `pady N`, and `frame ANCHOR` (from `fr`). Each list starts from the defaults: `top`, no expand, no fill, the anchor `center`, and no padding. `padx N` is N pixels in all, half on each side. The padding of the old syntax only makes the parcel larger: the widget sits at its anchor in the whole parcel. A later `pack configure` gives the widget the layout of the new syntax again.

            The windows go in order, and an error stops the ones after it. A word list with an error leaves a packed widget in its place, with the defaults and the words before the error, as Tk does. A prefix of 2 letters or more names the verb, such as `ap`.
        }
        returns {An empty string.}
        see {{pack configure} {pack before} {pack after} {pack unpack}}
        example {
            frame .oa -width 100 -height 100
            frame .oa.a -width 10 -height 20
            pack append .oa .oa.a {left padx 20 expand}
            pack info .oa.a
        } {-in .oa -anchor center -expand 1 -fill none -ipadx 0 -ipady 0 -padx 10 -pady 0 -side left} -tcl 8.6
        error {pack append .oa .oa.a} {wrong # args: window ".oa.a" should be followed by options} {TCL WRONGARGS} -tcl 8.6
        error {pack append .oa .oa.a {fil}} {bad option "fil": should be top, bottom, left, right, expand, fill, fillx, filly, padx, pady, or frame} NONE -tcl 8.6
        error {pack append .oa .oa.a {padx}} {wrong # args: "padx" option must be followed by screen distance} {TCL WRONGARGS} -tcl 8.6
        error {pack append .oa .oa.a {frame}} {wrong # args: "frame" option must be followed by anchor point} {TCL WRONGARGS} -tcl 8.6
        error {pack append .oa . top} {can't pack . inside .oa} NONE -tcl 8.6
        error {pack append .oa .oa.a top} {bad option "append": must be configure, content, forget, info, or propagate} {TCL LOOKUP INDEX option append} -tcl 9.1
    }

    subcommand before {
        since 1.0.0-beta.10
        synopsis {pack before WINDOW OTHER WORDS ?OTHER WORDS ...?}
        summary {Packs widgets before a packed widget, with the old syntax of Tk 3.}
        description {
            Each OTHER goes into the list of the container of WINDOW: the first one before WINDOW, and each next one after the one before it. WORDS are those of `pack append`. WINDOW must be packed. A prefix of 1 letter or more names the verb.
        }
        returns {An empty string.}
        see {{pack append} {pack after}}
        example {
            frame .ob
            foreach n {a b c} { frame .ob.$n }
            pack .ob.a
            pack before .ob.a .ob.b top .ob.c top
            pack slaves .ob
        } {.ob.b .ob.c .ob.a} -tcl 8.6
        error {pack before .ob.none .ob.a top} {bad window path name ".ob.none"} {TK LOOKUP WINDOW .ob.none} -tcl 8.6
        error {frame .ob2; pack before .ob2 .ob.a top} {window ".ob2" isn't packed} {TK PACK NOT_PACKED} -tcl 8.6
        error {pack before .ob.a .ob.b top} {bad option "before": must be configure, content, forget, info, or propagate} {TCL LOOKUP INDEX option before} -tcl 9.1
    }

    subcommand after {
        since 1.0.0-beta.10
        synopsis {pack after WINDOW OTHER WORDS ?OTHER WORDS ...?}
        summary {Packs widgets after a packed widget, with the old syntax of Tk 3.}
        description {
            Each OTHER goes into the list of the container of WINDOW, after WINDOW and the ones before it. WORDS are those of `pack append`. An OTHER that is WINDOW keeps its place and gets its words. WINDOW must be packed. A prefix of 2 letters or more names the verb, such as `af`.
        }
        returns {An empty string.}
        see {{pack append} {pack before}}
        example {
            frame .of
            foreach n {a b c} { frame .of.$n }
            pack .of.a .of.b
            pack after .of.a .of.c {right expand}
            list [pack slaves .of] [dict get [pack info .of.c] -side]
        } {{.of.a .of.c .of.b} right} -tcl 8.6
        error {frame .of2; pack after .of2 .of.a top} {window ".of2" isn't packed} {TK PACK NOT_PACKED} -tcl 8.6
        error {pack after .of.a .of.b top} {bad option "after": must be configure, content, forget, info, or propagate} {TCL LOOKUP INDEX option after} -tcl 9.1
    }

    subcommand unpack {
        since 1.0.0-beta.10
        synopsis {pack unpack WINDOW}
        summary {Takes a widget out of the list of its container, with the old syntax of Tk 3.}
        description {
            The same as `pack forget` for one widget. A WINDOW that is not packed is left as it is.
        }
        returns {An empty string.}
        see {{pack forget}}
        example {
            frame .ou
            frame .ou.a
            pack .ou.a
            pack unpack .ou.a
            pack slaves .ou
        } {} -tcl 8.6
        error {pack unpack .ou.a extra} {wrong # args: should be "pack unpack window"} {TCL WRONGARGS} -tcl 8.6
        error {pack unpack .ou.none} {bad window path name ".ou.none"} {TK LOOKUP WINDOW .ou.none} -tcl 8.6
        error {pack unpack .ou.a} {bad option "unpack": must be configure, content, forget, info, or propagate} {TCL LOOKUP INDEX option unpack} -tcl 9.1
    }
}
