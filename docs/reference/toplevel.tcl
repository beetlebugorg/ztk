# The widget reference: toplevel. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command toplevel {
    area windows
    kind widget
    since 1.0.0-beta.1
    synopsis {toplevel PATHNAME ?OPTION VALUE ...?}
    summary {Makes a toplevel: a widget with a window of its own on the desktop.}
    description {
        Makes a toplevel widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A toplevel is a frame in a platform window of its own. `wm` sets its title, its size, and its other properties, and `destroy` closes it. The main window `.` is a toplevel too.

        The parent of PATHNAME must exist, and PATHNAME must not. The title of the new window is the last part of the path name. A toplevel is a `Toplevel` in CSS and for the option database, unless `-class` gives it another class.

        `-class`, `-colormap`, `-container`, `-screen`, `-use`, and `-visual` take a value only at the creation of the toplevel. `configure` of one of them gives an error. On the web, a second toplevel has no canvas of its own.
    }
    returns {PATHNAME.}
    difference {ztk embeds no window: a `-use` with the ID of a ztk window that is not a container gives the error of Tk, and each other `-use` other than an empty string gives `couldn't create child of window`, which Tk 8.6.16 gives for an ID that is not a window.}
    difference {`-screen`, `-container`, `-highlightbackground`, and `-highlightcolor` are stored with no effect. `-colormap` and `-visual` are checked as in Tk and have no effect: ztk draws in true color only, so a visual class such as `pseudocolor` gives `couldn't find an appropriate visual`, and a colormap of a window is not checked against its visual. `-highlightthickness` has no effect on the size.}
    difference {The menu bar that ztk renders on Linux and the web is part of the toplevel, so `winfo height` of the toplevel includes the bar.}
    see {frame {toplevel configure}}
    example {
        toplevel .prefs
        wm title .prefs Preferences
        wm title .prefs
    } Preferences
    example {
        toplevel .about
        list [winfo toplevel .about] [wm title .about]
    } {.about about} -note {The default title is the last part of the path name.}
    example {winfo class [toplevel .go]} Toplevel
    error {toplevel .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        toplevel .twice
        toplevel .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {toplevel .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {toplevel} {wrong # args: should be "toplevel pathName ?-option value ...?"} {TCL WRONGARGS}
    option -borderwidth {
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the toplevel.}
        description {
            The width of the border around the toplevel. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            toplevel .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {toplevel .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {toplevel .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -class {
        value TEXT
        type string
        default Toplevel
        dbname class
        dbclass Class
        summary {The class of the toplevel for the option database and for `bind`.}
        description {
            The class name that `winfo class` gives. The option database and the bindings of the class use it. Set it only at the creation of the toplevel.
        }
        example {
            toplevel .class -class Panel
            winfo class .class
        } Panel
        error {toplevel .class2; .class2 configure -class Other} {can't modify -class option after widget is created} {TK FRAME CREATE_ONLY}
    }
    option -menu {
        value MENU
        type {widget path name}
        default {}
        dbname menu
        dbclass Menu
        summary {The menu bar of the toplevel.}
        description {
            The path name of a `menu` widget. The toplevel shows the entries of the menu as its menu bar. On macOS and Windows the bar is the menu bar of the system. On the other platforms ztk renders the bar at the top of the toplevel, and `winfo height` includes it. An empty value removes the bar.
        }
        example {
            menu .menubar
            .menubar add command -label Quit
            toplevel .menu -menu .menubar
            .menu cget -menu
        } .menubar
        noerrors {ztk stores each value with no check, as Tk 8.6.16 does.}
    }
    option -relief {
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
            toplevel .relief -relief groove
            .relief cget -relief
        } groove
        error {toplevel .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -screen {
        value SCREEN
        type string
        default {}
        dbname screen
        dbclass Screen
        summary {The X11 display and screen of the toplevel.}
        description {
            In Tk on X11, the value names the display of the new window, such as `:0`. Set it only at the creation of the toplevel. ztk has one display with one screen, and the toplevel opens on it. Its names are `:0` and the display of `$env(DISPLAY)`, each with the screen `.0` or none. Any other name is an error.
        }
        example {
            toplevel .screen -screen {}
            .screen cget -screen
        } {}
        error {toplevel .screen2; .screen2 configure -screen :0} {can't modify -screen option after widget is created} {TK FRAME CREATE_ONLY}
    }
    option -use {
        value WINDOW
        type string
        default {}
        dbname use
        dbclass Use
        summary {The ID of a window of another application to embed the toplevel in.}
        description {
            In Tk, the toplevel becomes a child of the window with this ID. Set it only at the creation of the toplevel. ztk embeds no window of another program: an empty string is the only value that makes the toplevel.
        }
        example {
            toplevel .use -use {}
            .use cget -use
        } {}
        error {toplevel .use2; .use2 configure -use 0x10} {can't modify -use option after widget is created} {TK FRAME CREATE_ONLY}
        error {toplevel .use3 -use 0x10} {couldn't create child of window "0x10"} {TK EMBED NO_TARGET}
        error {frame .plain; toplevel .use4 -use [winfo id .plain]} {window ".plain" doesn't have -container option set} {TK EMBED CONTAINER}
        error {toplevel .use4 -use abc} {expected integer but got "abc"} {TCL VALUE NUMBER}
    }
    option -background {
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the toplevel.}
        description {
            The color that fills the toplevel. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            toplevel .background -background {#336699}
            .background cget -background
        } {#336699}
        error {toplevel .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
        example {
            toplevel .background3 -background {}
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
            toplevel .bgimage -backgroundimage bgpic
            list [.bgimage cget -bgimg] [image inuse bgpic]
        } {bgpic 1}
        error {toplevel .bgimage2 -backgroundimage nosuchimage} {image "nosuchimage" does not exist} {TK LOOKUP IMAGE nosuchimage} -tcl 9.1
    }
    option -colormap {
        value TEXT
        type string
        default {}
        dbname colormap
        dbclass Colormap
        summary {The colormap of the toplevel, a feature of X11.}
        description {
            In Tk on X11, `new` gives the toplevel a colormap of its own. Set it only at the creation of the toplevel. ztk checks that a window name exists, and the value has no effect.
        }
        example {
            toplevel .colormap -colormap new
            .colormap cget -colormap
        } new
        error {toplevel .colormap2; .colormap2 configure -colormap new} {can't modify -colormap option after widget is created} {TK FRAME CREATE_ONLY}
        error {toplevel .colormap3 -colormap nowin} {bad window path name "nowin"} {TK LOOKUP WINDOW nowin}
    }
    option -container {
        value BOOLEAN
        type boolean
        default 0
        dbname container
        dbclass Container
        summary {Whether the toplevel holds the window of another application, a feature of X11.}
        description {
            In Tk, a container holds an embedded window of another application. Set it only at the creation of the toplevel. ztk stores the value with no effect.
        }
        example {
            toplevel .container -container 0
            .container cget -container
        } 0
        error {toplevel .container2; .container2 configure -container 1} {can't modify -container option after widget is created} {TK FRAME CREATE_ONLY}
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the toplevel.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            toplevel .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {toplevel .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -height {
        value DISTANCE
        type {screen distance}
        default 0
        dbname height
        dbclass Height
        summary {The height that the toplevel asks for.}
        description {
            With a geometry manager inside the toplevel, such as `pack` or `grid`, the size of the children sets the size of the toplevel, and this option has an effect only after `pack propagate` or `grid propagate` is off. 0 asks for no height.
        }
        example {
            toplevel .height -height 4
            .height cget -height
        } 4
        error {toplevel .height2 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {toplevel .height2 -height x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the toplevel has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the toplevel does not have the focus. ztk stores the value with no effect.
        }
        example {
            toplevel .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {toplevel .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the toplevel has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the toplevel has the focus. ztk stores the value with no effect.
        }
        example {
            toplevel .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {toplevel .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 0
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the toplevel that shows the focus. The modern theme stores the value with no effect on the size.
        }
        example {
            toplevel .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {toplevel .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {toplevel .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -padx {
        value DISTANCE
        type {screen distance}
        default 0
        dbname padX
        dbclass Pad
        summary {The space between the left and the right sides of the toplevel and its children.}
        description {
            The geometry managers put the children inside this space. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            toplevel .padx -padx 4
            .padx cget -padx
        } 4
        error {toplevel .padx2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {toplevel .padx2 -padx x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -pady {
        value DISTANCE
        type {screen distance}
        default 0
        dbname padY
        dbclass Pad
        summary {The space between the top and the bottom of the toplevel and its children.}
        description {
            The geometry managers put the children inside this space. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            toplevel .pady -pady 4
            .pady cget -pady
        } 4
        error {toplevel .pady2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {toplevel .pady2 -pady x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -takefocus {
        value TEXT
        type string
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the toplevel.}
        description {
            `1` puts the toplevel in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            toplevel .takefocus -takefocus 1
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
        summary {The visual of the toplevel, a feature of X11.}
        description {
            In Tk on X11, the visual sets the color model of the window. Set it only at the creation of the toplevel. ztk checks the value as Tk does and draws in true color: a class such as `pseudocolor` or `grayscale` is an error, and `truecolor`, `directcolor`, `best`, `default`, a visual ID, or a window are accepted. `directcolor`, the ID `0x22`, or a window with that visual makes `winfo visual` give `directcolor`. The drawing does not change.
        }
        example {
            toplevel .visual -visual {}
            .visual cget -visual
        } {}
        error {toplevel .visual2; .visual2 configure -visual best} {can't modify -visual option after widget is created} {TK FRAME CREATE_ONLY}
        error {toplevel .visual3 -visual pseudocolor} {couldn't find an appropriate visual} {TK VISUAL INAPPROPRIATE}
        error {toplevel .visual4 -visual weird} {unknown or ambiguous visual name "weird": class must be best, directcolor, grayscale, greyscale, pseudocolor, staticcolor, staticgray, staticgrey, truecolor, or default} {TK LOOKUP VISUAL weird}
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
            toplevel .tile -tile yes
            .tile cget -tile
        } 1
        error {toplevel .tile2 -tile maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -width {
        value DISTANCE
        type {screen distance}
        default 0
        dbname width
        dbclass Width
        summary {The width that the toplevel asks for.}
        description {
            With a geometry manager inside the toplevel, such as `pack` or `grid`, the size of the children sets the size of the toplevel, and this option has an effect only after `pack propagate` or `grid propagate` is off. 0 asks for no width.
        }
        example {
            toplevel .width -width 4
            .width cget -width
        } 4
        error {toplevel .width2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {toplevel .width2 -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the toplevel.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{toplevel configure}}
        example {
            toplevel .cg -relief sunken
            .cg cget -relief
        } sunken
        error {toplevel .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {toplevel .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the toplevel.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{toplevel cget}}
        example {
            toplevel .cf -relief sunken
            .cf configure -relief
        } {-relief relief Relief flat sunken}
        example {
            toplevel .cf2
            llength [.cf2 configure]
        } 21 -tcl 8.6
        example {
            toplevel .cf9
            llength [.cf9 configure]
        } 24 -tcl 9.1
        error {toplevel .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {toplevel .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
