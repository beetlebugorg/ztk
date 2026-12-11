# The widget reference: frame. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command frame {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {frame PATHNAME ?OPTION VALUE ...?}
    summary {Makes a frame: an empty widget that holds and groups other widgets.}
    description {
        Makes a frame widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A frame shows only its background and its border. A script puts other widgets inside it with a geometry manager, such as `pack` or `grid`, to group them.

        The parent of PATHNAME must exist, and PATHNAME must not. A frame is a `Frame` in CSS and for the option database, unless `-class` gives it another class. `ztk::class` gives it a style class for a stylesheet.

        `-class`, `-colormap`, `-container`, and `-visual` take a value only at the creation of the frame. `configure` of one of them gives an error.
    }
    returns {PATHNAME.}
    difference {`-container`, `-highlightbackground`, and `-highlightcolor` are stored with no effect. `-colormap` and `-visual` are checked as in Tk and have no effect: ztk draws in true color only, so a visual class such as `pseudocolor` gives `couldn't find an appropriate visual`, and a colormap of a window is not checked against its visual. `-highlightthickness` has no effect on the size.}
    see {label button {frame configure}}
    example {
        frame .toolbar -borderwidth 2 -relief raised
        button .toolbar.open -text Open
        pack .toolbar.open -side left
        winfo children .toolbar
    } .toolbar.open
    example {
        frame .box -width 120 -height 40
        update
        list [winfo reqwidth .box] [winfo reqheight .box]
    } {120 40} -note {A frame with no children asks for its `-width` and `-height`.}
    example {winfo class [frame .go]} Frame
    error {frame .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        frame .twice
        frame .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {frame .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {frame} {wrong # args: should be "frame pathName ?-option value ...?"} {TCL WRONGARGS}
    option -borderwidth {
        look {0 1 4} -with {-relief solid -width 60 -height 30}
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the frame.}
        description {
            The width of the border around the frame. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            frame .borderwidth -borderwidth 3
            frame .borderwidth.c -width 20 -height 20
            pack .borderwidth.c
            update
            winfo reqwidth .borderwidth
        } 26
        error {frame .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {frame .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -class {
        value TEXT
        type string
        default Frame
        dbname class
        dbclass Class
        summary {The class of the frame for the option database and for `bind`.}
        description {
            The class name that `winfo class` gives. The option database and the bindings of the class use it. Set it only at the creation of the frame.
        }
        example {
            frame .class -class Panel
            winfo class .class
        } Panel
        error {frame .class2; .class2 configure -class Other} {can't modify -class option after widget is created} {TK FRAME CREATE_ONLY}
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-borderwidth 4 -width 60 -height 30}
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
            frame .relief -relief groove
            .relief cget -relief
        } groove
        error {frame .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-width 60 -height 30}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the frame.}
        description {
            The color that fills the frame. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            frame .background -background {#336699}
            .background cget -background
        } {#336699}
        error {frame .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
        example {
            frame .background3 -background {}
            .background3 cget -background
        } {} -note {An empty value draws no background and no border.}
    }
    option -backgroundimage {
        value IMAGE
        type image
        default {}
        dbname backgroundImage
        dbclass BackgroundImage
        tcl 9.1
        summary {An image in the background, in Tcl 9.1 mode.}
        description {
            The image shows inside the highlight ring and the border, over the background color: at the center and cut to the area, or tiled from the top left with `-tile`. An empty value shows no image. `-bgimg` is the same option. Tk 9 has this option, so it exists only in Tcl 9.1 mode.
        }
        example {
            image create photo bgpic -width 4 -height 4
            frame .bgimage -backgroundimage bgpic
            list [.bgimage cget -bgimg] [image inuse bgpic]
        } {bgpic 1}
        error {frame .bgimage2 -backgroundimage nosuchimage} {image "nosuchimage" does not exist} {TK LOOKUP IMAGE nosuchimage} -tcl 9.1
    }
    option -colormap {
        value TEXT
        type string
        default {}
        dbname colormap
        dbclass Colormap
        summary {The colormap of the frame, a feature of X11.}
        description {
            In Tk on X11, `new` gives the frame a colormap of its own. Set it only at the creation of the frame. ztk checks that a window name exists, and the value has no effect.
        }
        example {
            frame .colormap -colormap new
            .colormap cget -colormap
        } new
        error {frame .colormap2; .colormap2 configure -colormap new} {can't modify -colormap option after widget is created} {TK FRAME CREATE_ONLY}
        error {frame .colormap3 -colormap nowin} {bad window path name "nowin"} {TK LOOKUP WINDOW nowin}
    }
    option -container {
        value BOOLEAN
        type boolean
        default 0
        dbname container
        dbclass Container
        summary {Whether the frame holds the window of another application, a feature of X11.}
        description {
            In Tk, a container holds an embedded window of another application. Set it only at the creation of the frame. ztk stores the value with no effect.
        }
        example {
            frame .container -container 0
            .container cget -container
        } 0
        error {frame .container2; .container2 configure -container 1} {can't modify -container option after widget is created} {TK FRAME CREATE_ONLY}
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the frame.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            frame .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {frame .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -height {
        look {10 24 40} -with {-width 60 -relief solid -borderwidth 1}
        value DISTANCE
        type {screen distance}
        default 0
        dbname height
        dbclass Height
        summary {The height that the frame asks for.}
        description {
            With a geometry manager inside the frame, such as `pack` or `grid`, the size of the children sets the size of the frame, and this option has an effect only after `pack propagate` or `grid propagate` is off. 0 asks for no height.
        }
        example {
            frame .height -height 4
            .height cget -height
        } 4
        error {frame .height2 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {frame .height2 -height x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the frame has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the frame does not have the focus. ztk stores the value with no effect.
        }
        example {
            frame .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {frame .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the frame has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the frame has the focus. ztk stores the value with no effect.
        }
        example {
            frame .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {frame .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 0
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the frame that shows the focus. The modern theme stores the value with no effect on the size.
        }
        example {
            frame .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {frame .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {frame .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -padx {
        value DISTANCE
        type {screen distance}
        default 0
        dbname padX
        dbclass Pad
        summary {The space between the left and the right sides of the frame and its children.}
        description {
            The geometry managers put the children inside this space. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            frame .padx -padx 10
            frame .padx.c -width 20 -height 20
            pack .padx.c
            update
            winfo reqwidth .padx
        } 40
        error {frame .padx2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {frame .padx2 -padx x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -pady {
        value DISTANCE
        type {screen distance}
        default 0
        dbname padY
        dbclass Pad
        summary {The space between the top and the bottom of the frame and its children.}
        description {
            The geometry managers put the children inside this space. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            frame .pady -pady 4
            .pady cget -pady
        } 4
        error {frame .pady2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {frame .pady2 -pady x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -takefocus {
        value TEXT
        type string
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the frame.}
        description {
            `1` puts the frame in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            frame .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -visual {
        value TEXT
        type string
        default {}
        dbname visual
        dbclass Visual
        summary {The visual of the frame, a feature of X11.}
        description {
            In Tk on X11, the visual sets the color model of the window. Set it only at the creation of the frame. ztk checks the value as Tk does and draws in true color: a class such as `pseudocolor` or `grayscale` is an error, and `truecolor`, `directcolor`, `best`, `default`, a visual ID, or a window are accepted. `directcolor`, the ID `0x22`, or a window with that visual makes `winfo visual` give `directcolor`. The drawing does not change.
        }
        example {
            frame .visual -visual {}
            .visual cget -visual
        } {}
        error {frame .visual2; .visual2 configure -visual best} {can't modify -visual option after widget is created} {TK FRAME CREATE_ONLY}
        error {frame .visual3 -visual pseudocolor} {couldn't find an appropriate visual} {TK VISUAL INAPPROPRIATE}
        error {frame .visual4 -visual weird} {unknown or ambiguous visual name "weird": class must be best, directcolor, grayscale, greyscale, pseudocolor, staticcolor, staticgray, staticgrey, truecolor, or default} {TK LOOKUP VISUAL weird}
    }
    option -tile {
        value BOOLEAN
        type boolean
        default 0
        dbname tile
        dbclass Tile
        tcl 9.1
        summary {Whether the background image repeats, in Tcl 9.1 mode.}
        description {
            With a true value, copies of `-backgroundimage` fill the area inside the border, from the top left. With a false value, the image shows one time at the center. Tk 9 has this option, so it exists only in Tcl 9.1 mode.
        }
        example {
            frame .tile -tile yes
            .tile cget -tile
        } 1
        error {frame .tile2 -tile maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -width {
        look {20 60 100} -with {-height 24 -relief solid -borderwidth 1}
        value DISTANCE
        type {screen distance}
        default 0
        dbname width
        dbclass Width
        summary {The width that the frame asks for.}
        description {
            With a geometry manager inside the frame, such as `pack` or `grid`, the size of the children sets the size of the frame, and this option has an effect only after `pack propagate` or `grid propagate` is off. 0 asks for no width.
        }
        example {
            frame .width -width 4
            .width cget -width
        } 4
        error {frame .width2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {frame .width2 -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the frame.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{frame configure}}
        example {
            frame .cg -relief sunken
            .cg cget -relief
        } sunken
        error {frame .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {frame .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the frame.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{frame cget}}
        example {
            frame .cf -relief sunken
            .cf configure -relief
        } {-relief relief Relief flat sunken}
        example {
            frame .cf2
            llength [.cf2 configure]
        } 18 -tcl 8.6
        example {
            frame .cf9
            llength [.cf9 configure]
        } 21 -tcl 9.1
        error {frame .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {frame .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
