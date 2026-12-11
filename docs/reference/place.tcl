# The reference of the geometry manager place. The format is the format
# of ztcl (docs/dev/reference-format.md in the ztcl repository).

command place {
    area geometry
    kind command
    since 1.0.0-beta.1
    synopsis {place WINDOW OPTION VALUE ?OPTION VALUE ...?}
    synopsis {place SUBCOMMAND WINDOW ?ARG ...?}
    summary {Puts a widget at a fixed place and size in a container, in pixels or in fractions of the container.}
    description {
        The geometry manager `place` gives each widget a position and a size of its own. A position or a size is a distance in pixels, a fraction of the container, or the sum of the two. The other widgets of the container have no effect on the place of the widget, so placed widgets can be on top of each other.

        A first word that starts with a dot is the same as `place configure`. The container is the parent of the widget, or the value of `-in`. `place` does not change the requested size of the container. A toplevel cannot be placed.
    }
    see {{place configure} {place info} {place forget} pack grid winfo}
    difference {The errors of `place` have the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TK GEOMETRY LOOP` or `TK VALUE PIXELS`.}
    difference {A widget that `place forget` removed keeps its old options in ztk. When it is placed again, each option that the call does not give has its old value. In Tk 8.6.16 the options go back to their defaults.}
    difference {`place configure WINDOW` gives the value of `-relx` and `-rely` as `0` for zero. Tk 8.6.16 gives `0.0`.}
    difference {A value of `-relx`, `-rely`, `-relwidth`, or `-relheight` that is not finite, such as `inf`, is an error in ztk. Tk 8.6.16 accepts it.}
    example {
        frame .box -width 200 -height 100
        pack .box
        label .box.tag -text Hi
        place .box.tag -relx 0.5 -rely 0.5 -anchor center
        update
        list [expr {[winfo x .box.tag] + [winfo width .box.tag] / 2}] [expr {[winfo y .box.tag] + [winfo height .box.tag] / 2}]
    } {100 50} -note {The center of the label is at the center of the frame.}
    example {
        frame .box2 -width 50 -height 50
        pack .box2
        frame .box2.a -width 20 -height 20
        place .box2.a -x 10 -y 10
        update
        list [winfo reqwidth .box2] [winfo manager .box2.a]
    } {50 place}
    error {place} {wrong # args: should be "place option|pathName args"} {TCL WRONGARGS}
    error {place bogus .} {bad option "bogus": must be configure, content, forget, info, or slaves} NONE -tcl 8.6
    error {place bogus .} {bad option "bogus": must be configure, content, forget, or info} NONE -tcl 9.1
    error {place .nope -x 1} {bad window path name ".nope"} NONE
    error {
        toplevel .top
        place .top -x 1
    } {can't use placer on top-level window ".top"; use wm command instead} NONE

    option -anchor {
        value ANCHOR
        type anchor
        default nw
        summary {The point of the widget that goes at the position of `-x` and `-y`.}
        description {
            `nw` puts the top left corner of the widget at the position. `center` puts the center of the widget there, and `se` the bottom right corner.
        }
        values {n ne e se s sw w nw center}
        example {
            frame .an -width 100 -height 100
            pack .an
            frame .an.a -width 20 -height 10
            place .an.a -x 50 -y 50 -anchor se
            update
            list [winfo x .an.a] [winfo y .an.a]
        } {30 40}
        error {place .an.a -anchor middle} {bad anchor "middle": must be n, ne, e, se, s, sw, w, nw, or center} NONE
    }
    option -bordermode {
        value MODE
        type {border mode}
        default inside
        summary {Whether the border of the container is part of the space of the widget.}
        description {
            `inside` measures the positions and the sizes from the inner edge of the border of the container. `outside` and `ignore` measure them from the outer edge of the container.
        }
        values {inside outside ignore}
        example {
            frame .bm -width 100 -height 100 -borderwidth 10
            pack .bm
            frame .bm.a -width 10 -height 10
            place .bm.a -x 0 -y 0
            update
            set r [winfo x .bm.a]
            place .bm.a -bordermode outside
            update
            lappend r [winfo x .bm.a]
        } {10 0}
        example {
            place .bm.a -relwidth 1 -bordermode inside
            update
            set r [winfo width .bm.a]
            place .bm.a -bordermode outside
            update
            lappend r [winfo width .bm.a]
        } {80 100}
        error {place .bm.a -bordermode bad} {bad bordermode "bad": must be inside, outside, or ignore} NONE -tcl 8.6
        error {place .bm.a -bordermode bad} {bad bordermode "bad": must be inside, ignore, or outside} NONE -tcl 9.1
    }
    option -height {
        value DISTANCE
        type {screen distance}
        default {}
        summary {The height of the widget in pixels, added to the height of `-relheight`.}
        description {
            An empty value, the default, uses the requested height of the widget when `-relheight` is empty too.
        }
        example {
            frame .he -width 100 -height 100
            pack .he
            frame .he.a -width 20 -height 10
            place .he.a -height 30
            update
            winfo height .he.a
        } 30
        error {place .he.a -height x} {bad screen distance "x"} NONE -tcl 8.6
        error {place .he.a -height x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -in {
        value CONTAINER
        type {window name}
        default {the parent}
        summary {The container that the position and the size are relative to.}
        description {
            CONTAINER must be the parent of the widget or a descendant of that parent, and it cannot be the widget itself.
        }
        example {
            frame .in
            frame .in.a
            frame .in.b
            place .in.b -in .in.a
            place slaves .in.a
        } .in.b
        error {
            frame .in2
            place .in2 -in .in2
        } {can't place .in2 relative to itself} {TK GEOMETRY LOOP} -tcl 8.6
        error {
            frame .in2n
            place .in2n -in .in2n
        } {can't place ".in2n" relative to itself} {TK GEOMETRY LOOP} -tcl 9.1
        error {
            frame .in3
            frame .in4
            frame .in4.a
            place .in4.a -in .in3
        } {can't place .in4.a relative to .in3} {TK GEOMETRY HIERARCHY} -tcl 8.6
        error {
            frame .in3n
            frame .in4n
            frame .in4n.an
            place .in4n.an -in .in3n
        } {can't place ".in4n.an" relative to ".in3n"} {TK GEOMETRY HIERARCHY} -tcl 9.1
    }
    option -relheight {
        value FRACTION
        type number
        default {}
        summary {The height of the widget as a fraction of the height of the container.}
        description {
            0.5 is half the height of the container, and 1 is its full height. `-height` adds pixels to it. An empty value uses no fraction.
        }
        example {
            frame .rh -width 100 -height 80
            pack .rh
            frame .rh.a
            place .rh.a -relheight 0.5 -height 4
            update
            winfo height .rh.a
        } 44
        error {place .rh.a -relheight x} {expected floating-point number but got "x"} NONE -tcl 8.6
        error {place .rh.a -relheight x} {expected floating-point number or "" but got "x"} NONE -tcl 9.1
    }
    option -relwidth {
        value FRACTION
        type number
        default {}
        summary {The width of the widget as a fraction of the width of the container.}
        description {
            0.5 is half the width of the container, and 1 is its full width. `-width` adds pixels to it. An empty value uses no fraction.
        }
        example {
            frame .rw -width 200 -height 50
            pack .rw
            frame .rw.a
            place .rw.a -relwidth 0.5
            update
            winfo width .rw.a
        } 100
        error {place .rw.a -relwidth x} {expected floating-point number but got "x"} NONE -tcl 8.6
        error {place .rw.a -relwidth x} {expected floating-point number or "" but got "x"} NONE -tcl 9.1
    }
    option -relx {
        value FRACTION
        type number
        default 0
        summary {The x position as a fraction of the width of the container.}
        description {
            0 is the left edge of the container and 1 is its right edge. `-x` adds pixels to it. A value below 0 or above 1 puts the widget outside the container.
        }
        example {
            frame .rx -width 200 -height 50
            pack .rx
            frame .rx.a -width 10 -height 10
            place .rx.a -relx 0.5 -x 5
            update
            winfo x .rx.a
        } 105
        error {place .rx.a -relx x} {expected floating-point number but got "x"} NONE
    }
    option -rely {
        value FRACTION
        type number
        default 0
        summary {The y position as a fraction of the height of the container.}
        description {
            0 is the top edge of the container and 1 is its bottom edge. `-y` adds pixels to it.
        }
        example {
            frame .ry -width 50 -height 100
            pack .ry
            frame .ry.a -width 10 -height 10
            place .ry.a -rely 0.25
            update
            winfo y .ry.a
        } 25
        error {place .ry.a -rely x} {expected floating-point number but got "x"} NONE
    }
    option -width {
        value DISTANCE
        type {screen distance}
        default {}
        summary {The width of the widget in pixels, added to the width of `-relwidth`.}
        description {
            An empty value, the default, uses the requested width of the widget when `-relwidth` is empty too.
        }
        example {
            frame .wi -width 200 -height 50
            pack .wi
            frame .wi.a -width 20 -height 10
            place .wi.a -width 30 -relwidth 0.5
            update
            winfo width .wi.a
        } 130
        error {place .wi.a -width x} {bad screen distance "x"} NONE -tcl 8.6
        error {place .wi.a -width x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -x {
        value DISTANCE
        type {screen distance}
        default 0
        summary {The x position in pixels, added to the position of `-relx`.}
        description {
            The distance from the left edge of the container to the point of `-anchor`. A negative value is allowed.
        }
        example {
            frame .xx -width 100 -height 50
            pack .xx
            frame .xx.a -width 10 -height 10
            place .xx.a -x 15
            update
            winfo x .xx.a
        } 15
        error {place .xx.a -x x} {bad screen distance "x"} NONE -tcl 8.6
        error {place .xx.a -x x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -y {
        value DISTANCE
        type {screen distance}
        default 0
        summary {The y position in pixels, added to the position of `-rely`.}
        description {
            The distance from the top edge of the container to the point of `-anchor`. A negative value is allowed.
        }
        example {
            frame .yy -width 100 -height 50
            pack .yy
            frame .yy.a -width 10 -height 10
            place .yy.a -y 5
            update
            winfo y .yy.a
        } 5
        error {place .yy.a -y z} {bad screen distance "z"} NONE -tcl 8.6
        error {place .yy.a -y z} {expected screen distance but got "z"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand configure {
        synopsis {place configure WINDOW}
        synopsis {place configure WINDOW OPTION}
        synopsis {place configure WINDOW OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of a placed widget.}
        description {
            With pairs of options and values, places WINDOW or changes its options, and keeps each option that the call does not give. With no option, gives a list with an entry for each option: the option, two empty elements, the default, and the value. With one OPTION, gives its entry. A widget that is not placed gives an empty string. An option name can be a unique short form, such as `-wi`.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {place {place info}}
        example {
            frame .cf
            frame .cf.a
            place configure .cf.a -x 10
            place configure .cf.a -x
        } {-x {} {} 0 10}
        example {
            frame .cf2
            frame .cf2.a
            place .cf2.a -wi 3
            dict get [place info .cf2.a] -width
        } 3
        error {
            frame .cf3
            place .cf3 -x
        } {value for "-x" missing} NONE
        error {
            frame .cf4
            place .cf4 -bogus 1
        } {unknown option "-bogus"} NONE
        error {place .cf5} {wrong # args: should be "place option|pathName args"} {TCL WRONGARGS}
    }

    subcommand forget {
        synopsis {place forget WINDOW}
        summary {Takes a widget out of the control of `place` and off the screen.}
        description {
            WINDOW is not shown, and still exists. A WINDOW that is not placed is left as it is.
        }
        returns {An empty string.}
        see {place}
        example {
            frame .fg
            frame .fg.a
            place .fg.a -x 1
            place forget .fg.a
            list [place slaves .fg] [winfo manager .fg.a]
        } {{} {}}
        error {place forget .fg.a x} {wrong # args: should be "place forget pathName"} {TCL WRONGARGS}
    }

    subcommand info {
        synopsis {place info WINDOW}
        summary {Gives the options of a placed widget.}
        description {
            Gives a list of option and value pairs: `-in`, `-x`, `-relx`, `-y`, `-rely`, `-width`, `-relwidth`, `-height`, `-relheight`, `-anchor`, and `-bordermode`, in that order. A widget that is not placed gives an empty string.
        }
        returns {A list of options and values, or an empty string.}
        see {{place configure}}
        example {
            frame .if
            frame .if.a
            place .if.a -x 10 -y 5 -relx 0.25
            place info .if.a
        } {-in .if -x 10 -relx 0.25 -y 5 -rely 0 -width {} -relwidth {} -height {} -relheight {} -anchor nw -bordermode inside}
        example {
            frame .if2
            place info .if2
        } {}
        error {place info .if2 x} {wrong # args: should be "place info pathName"} {TCL WRONGARGS}
    }

    subcommand slaves {
        synopsis {place slaves CONTAINER}
        summary {Gives the widgets that `place` puts in a container.}
        description {
            Gives the names of the placed widgets whose container is CONTAINER. `place content` is the same command.
        }
        returns {A list of widget names.}
        see {{place content}}
        example {
            frame .sl
            frame .sl.a
            place .sl.a -x 0
            place slaves .sl
        } .sl.a
        error {place slaves .sl x} {wrong # args: should be "place slaves pathName"} {TCL WRONGARGS}
        error {place slaves .sl.none} {bad window path name ".sl.none"} NONE
    }

    subcommand content {
        synopsis {place content CONTAINER}
        summary {Gives the widgets that `place` puts in a container.}
        description {
            The same command as `place slaves`, with the name of Tk 8.7 and later.
        }
        returns {A list of widget names.}
        see {{place slaves}}
        example {
            frame .ct
            frame .ct.a
            place .ct.a -x 0
            place content .ct
        } .ct.a
        error {place content .ct x} {wrong # args: should be "place content pathName"} {TCL WRONGARGS}
    }
}
