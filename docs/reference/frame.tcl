# The widget reference: frame. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command frame {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {frame PATHNAME ?OPTION VALUE ...?}
    summary {Makes a frame: an empty widget that holds other widgets and groups them for a geometry manager.}
    description {
        Makes a frame widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A frame shows only its background and its border. Its use is as a parent: the widgets inside it go in with `pack`, `grid`, or `place`, and the frame gets the size that they need, unless `-width` and `-height` set it and the geometry manager of its children is off.

        The parent of PATHNAME must exist, and PATHNAME must not. A frame is a `Frame` in CSS and for the option database, or the class of `-class`, and `ztk::class` gives it a style class for a stylesheet.

        `-class`, `-colormap`, `-container`, and `-visual` are set only when the frame is made, as in Tk. The theme draws the border, so `-borderwidth`, `-padx`, and `-pady` default to 0, and a value of the script overrides the theme.

        An option needs its full name or a short form of its own, such as `-bg` for `-background`.
    }
    returns {PATHNAME.}
    difference {A change of `-class`, `-colormap`, `-container`, or `-visual` after the frame is made gives the message of Tk with `-errorcode NONE`, where Tk 8.6.15 gives `TK FRAME CREATE_ONLY`. `-colormap` and `-visual` accept any value ([ztk issue 644](https://github.com/beetlebugorg/ztk/issues/644)).}
    see {labelframe toplevel ttk::frame pack grid {frame configure}}
    example {winfo class [frame .box]} Frame
    example {
        frame .row
        label .row.name -text Name
        pack .row.name
        winfo children .row
    } .row.name
    error {frame .x -foo b} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        frame .twice
        frame .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {frame .no.f} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {frame} {wrong # args: should be "frame pathName ?-option value ...?"} {TCL WRONGARGS}
    option -background {
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the frame.}
        description {
            The color of the frame. `-bg` is the same option. With no value from the script, `cget` gives the color of the theme, which can differ from the default of the option database: `.f configure -background` lists both. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            frame .bg -bg red
            .bg cget -background
        } red
        error {frame .bg2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border, in place of the border of the theme.}
        description {
            The width of the border around the frame. `-bd` is the same option. The default 0 leaves the border to the theme. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            frame .bd -bd 3
            .bd cget -borderwidth
        } 3
        error {frame .bd2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS}
    }
    option -class {
        value NAME
        type {class name}
        default Frame
        dbname class
        dbclass Class
        summary {The class of the frame for the option database and for bind, set only when the frame is made.}
        description {
            The class of the frame, in place of `Frame`. `winfo class` gives it, the option database finds the options of the class, and `bind` of the class name binds each frame of the class. The value is set only when the frame is made.
        }
        noerrors {Each name is a valid class name.}
        example {winfo class [frame .cl -class Panel]} Panel
        error {
            frame .cl2
            .cl2 configure -class Panel
        } {can't modify -class option after widget is created} NONE
    }
    option -colormap {
        value COLORMAP
        type {new or window path}
        default {}
        dbname colormap
        dbclass Colormap
        summary {The colormap of the frame in Tk on X11, set only when the frame is made.}
        description {
            In Tk on X11, `new` gives the frame its own colormap, and a window path shares the colormap of that window. An empty value uses the colormap of the parent. ztk stores the value for `cget`, and it has no colormaps.
        }
        example {
            frame .cm -colormap new
            .cm cget -colormap
        } new
        error {
            frame .cm2
            .cm2 configure -colormap new
        } {can't modify -colormap option after widget is created} NONE
    }
    option -container {
        value BOOLEAN
        type boolean
        default 0
        dbname container
        dbclass Container
        summary {Marks the frame as the place of a window of another application, set only when the frame is made.}
        description {
            In Tk, a container frame holds a toplevel of another application that `-use` puts in it. The frame has no children of its own then. ztk stores the value for `cget`.
        }
        example {
            frame .ct -container 1
            .ct cget -container
        } 1
        error {frame .ct2 -container x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
        error {
            frame .ct3
            .ct3 configure -container 1
        } {can't modify -container option after widget is created} NONE
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the frame.}
        description {
            A cursor name of Tk, such as `hand2`, as the first word of a list. The names are the names of the cursor font of X and the names of Tk on Windows, such as `size_we`, in any case. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            frame .cu -cursor hand2
            .cu cget -cursor
        } hand2
        error {frame .cu2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -height {
        value DISTANCE
        type {screen distance}
        default 0
        dbname height
        dbclass Height
        summary {The height of the frame, when no geometry manager of its children sets it.}
        description {
            The height of the frame. 0 is no height of its own. A frame with children in `pack` or `grid` gets the height that they need, unless `pack propagate` or `grid propagate` of the frame is off.
        }
        example {
            frame .he -width 100 -height 50
            list [winfo reqwidth .he] [winfo reqheight .he]
        } {100 50}
        example {
            frame .he2 -height 2c
            expr {[winfo reqheight .he2] > 50}
        } 1
        error {frame .he3 -height x} {bad screen distance "x"} {TK VALUE PIXELS}
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the frame has no focus, in the look of Tk on X11.}
        description {The color of the highlight ring of `-highlightthickness` while the frame does not have the focus.}
        example {
            frame .hb -highlightbackground white
            .hb cget -highlightbackground
        } white
        error {frame .hb2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the frame has the focus, in the look of Tk on X11.}
        description {The color of the highlight ring of `-highlightthickness` while the frame has the focus.}
        example {
            frame .hc -highlightcolor blue
            .hc cget -highlightcolor
        } blue
        error {frame .hc2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 0
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the frame that shows the focus. The modern theme draws the focus with the stylesheet, so it stores the value with no effect on the size.
        }
        example {
            frame .ht -highlightthickness 4
            .ht cget -highlightthickness
        } 4
        error {frame .ht2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS}
    }
    option -padx {
        value DISTANCE
        type {screen distance}
        default 0
        dbname padX
        dbclass Pad
        summary {The space at the left and the right of the children of the frame.}
        description {
            Space inside the border at the left and the right, which the geometry manager of the children leaves free. A frame of a fixed `-width` keeps that width.
        }
        example {
            frame .px -padx 10
            .px cget -padx
        } 10
        error {frame .px2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS}
    }
    option -pady {
        value DISTANCE
        type {screen distance}
        default 0
        dbname padY
        dbclass Pad
        summary {The space above and below the children of the frame.}
        description {Space inside the border above and below, which the geometry manager of the children leaves free.}
        example {
            frame .py -pady 6
            .py cget -pady
        } 6
        error {frame .py2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS}
    }
    option -relief {
        value RELIEF
        type relief
        default flat
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. A border shows only with a `-borderwidth` above 0 or a border of the theme.
        }
        values {flat groove raised ridge solid sunken}
        example {
            frame .re -relief groove -bd 2
            .re cget -relief
        } groove
        error {frame .re2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -takefocus {
        value VALUE
        type {boolean, empty, or script}
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the frame.}
        description {
            `1` puts the frame in the order of the Tab key, and `0`, the default of a frame, leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            frame .tf -takefocus 1
            .tf cget -takefocus
        } 1
    }
    option -visual {
        value VISUAL
        type {visual name}
        default {}
        dbname visual
        dbclass Visual
        summary {The visual of the frame in Tk on X11, set only when the frame is made.}
        description {
            In Tk on X11, the visual class of the frame, such as `truecolor`, or `default` and `best`. An empty value uses the visual of the parent. ztk stores the value for `cget`.
        }
        example {
            frame .vi -visual default
            .vi cget -visual
        } default
        error {
            frame .vi2
            .vi2 configure -visual best
        } {can't modify -visual option after widget is created} NONE
    }
    option -width {
        value DISTANCE
        type {screen distance}
        default 0
        dbname width
        dbclass Width
        summary {The width of the frame, when no geometry manager of its children sets it.}
        description {
            The width of the frame. 0 is no width of its own. A frame with children in `pack` or `grid` gets the width that they need, unless the propagation of its geometry manager is off.
        }
        example {
            frame .wi -width 50 -padx 10
            winfo reqwidth .wi
        } 50
        error {frame .wi2 -width x} {bad screen distance "x"} {TK VALUE PIXELS}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the frame.}
        description {
            Gives the value of OPTION, with its full name. With no value from the script, the value is the value of the theme or the default of the option database. A short form such as `-bg` works.
        }
        returns {The value of the option.}
        see {{frame configure}}
        example {
            frame .cg -relief sunken
            .cg cget -relief
        } sunken
        error {frame .cg2; .cg2 cget -nope} {unknown option "-nope"} {TK LOOKUP OPTION -nope}
        error {frame .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the frame.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error. `-class`, `-colormap`, `-container`, and `-visual` give an error here.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{frame cget}}
        example {
            frame .cf -relief raised
            .cf configure -relief
        } {-relief relief Relief flat raised}
        example {
            frame .cf2
            llength [.cf2 configure]
        } 18
        error {frame .cf3; .cf3 configure -relief raised -width} {value for "-width" missing} {TK VALUE_MISSING}
        error {frame .cf4; .cf4 nope} {bad option "nope": must be cget or configure} {TCL LOOKUP INDEX option nope}
    }
}
