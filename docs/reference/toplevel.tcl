# The widget reference: toplevel. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command toplevel {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {toplevel PATHNAME ?OPTION VALUE ...?}
    summary {Makes a toplevel: a window of its own, with a title bar of the window manager, that holds other widgets.}
    description {
        Makes a toplevel widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A toplevel is a toplevel in its own window: `wm` sets its title, its size, and its place, and `-menu` gives it a menu bar. The widgets inside it go in with `pack`, `grid`, or `place`. `destroy` closes the window and each widget in it.

        The parent of PATHNAME must exist, and PATHNAME must not. A toplevel is a `Toplevel` in CSS and for the option database, or the class of `-class`. With `--headless` a toplevel has no window on the screen, and each command works as with one.

        `-class`, `-colormap`, `-container`, `-screen`, `-use`, and `-visual` are set only when the toplevel is made, as in Tk. The theme draws the border, so `-borderwidth`, `-padx`, and `-pady` default to 0.

        An option needs its full name or a short form of its own, such as `-bg` for `-background`.
    }
    returns {PATHNAME.}
    difference {A change of an option of the start (`-class`, `-colormap`, `-container`, `-screen`, `-use`, `-visual`) after the toplevel is made gives the message of Tk with `-errorcode NONE`, where Tk 8.6.15 gives `TK FRAME CREATE_ONLY` for a frame. `-colormap`, `-visual`, `-screen`, and `-use` accept any value ([ztk issue 644](https://github.com/beetlebugorg/ztk/issues/644)).}
    see {frame wm menu destroy {toplevel configure}}
    example {winfo class [toplevel .box]} Toplevel
    example {
        toplevel .dlg
        wm title .dlg Settings
        wm title .dlg
    } Settings
    example {
        toplevel .win
        label .win.name -text Name
        pack .win.name
        list [winfo toplevel .win.name] [winfo children .win]
    } {.win .win.name}
    error {toplevel .x -foo b} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        toplevel .twice
        toplevel .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {toplevel .no.f} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {toplevel} {wrong # args: should be "toplevel pathName ?-option value ...?"} {TCL WRONGARGS}
    option -background {
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the toplevel.}
        description {
            The color of the toplevel. `-bg` is the same option. With no value from the script, `cget` gives the color of the theme, which can differ from the default of the option database: `.f configure -background` lists both. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            toplevel .bg -bg red
            .bg cget -background
        } red
        error {toplevel .bg2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border, in place of the border of the theme.}
        description {
            The width of the border around the toplevel. `-bd` is the same option. The default 0 leaves the border to the theme. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            toplevel .bd -bd 3
            .bd cget -borderwidth
        } 3
        error {toplevel .bd2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS}
    }
    option -class {
        value NAME
        type {class name}
        default Toplevel
        dbname class
        dbclass Class
        summary {The class of the toplevel for the option database and for bind, set only when the toplevel is made.}
        description {
            The class of the toplevel, in place of `Toplevel`. `winfo class` gives it, the option database finds the options of the class, and `bind` of the class name binds each toplevel of the class. The value is set only when the toplevel is made.
        }
        noerrors {Each name is a valid class name.}
        example {winfo class [toplevel .cl -class Dialog]} Dialog
        error {
            toplevel .cl2
            .cl2 configure -class Panel
        } {can't modify -class option after widget is created} NONE
    }
    option -colormap {
        value COLORMAP
        type {new or window path}
        default {}
        dbname colormap
        dbclass Colormap
        summary {The colormap of the toplevel in Tk on X11, set only when the toplevel is made.}
        description {
            In Tk on X11, `new` gives the toplevel its own colormap, and a window path shares the colormap of that window. An empty value uses the colormap of the parent. ztk stores the value for `cget`, and it has no colormaps.
        }
        example {
            toplevel .cm -colormap new
            .cm cget -colormap
        } new
        error {
            toplevel .cm2
            .cm2 configure -colormap new
        } {can't modify -colormap option after widget is created} NONE
    }
    option -container {
        value BOOLEAN
        type boolean
        default 0
        dbname container
        dbclass Container
        summary {Marks the toplevel as the place of a window of another application, set only when the toplevel is made.}
        description {
            In Tk, a container toplevel holds a toplevel of another application that `-use` puts in it, and it has no children of its own then. ztk stores the value for `cget`.
        }
        example {
            toplevel .ct -container 1
            .ct cget -container
        } 1
        error {toplevel .ct2 -container x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
        error {
            toplevel .ct3
            .ct3 configure -container 1
        } {can't modify -container option after widget is created} NONE
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the toplevel.}
        description {
            A cursor name of Tk, such as `hand2`, as the first word of a list. The names are the names of the cursor font of X and the names of Tk on Windows, such as `size_we`, in any case. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            toplevel .cu -cursor hand2
            .cu cget -cursor
        } hand2
        error {toplevel .cu2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -height {
        value DISTANCE
        type {screen distance}
        default 0
        dbname height
        dbclass Height
        summary {The height of the toplevel, when no geometry manager of its children sets it.}
        description {
            The height of the toplevel. 0 is no height of its own. A toplevel with children in `pack` or `grid` gets the height that they need, unless `pack propagate` or `grid propagate` of the toplevel is off.
        }
        example {
            toplevel .he -width 100 -height 50
            list [winfo reqwidth .he] [winfo reqheight .he]
        } {100 50}
        example {
            toplevel .he2 -height 2c
            expr {[winfo reqheight .he2] > 50}
        } 1
        error {toplevel .he3 -height x} {bad screen distance "x"} {TK VALUE PIXELS}
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the toplevel has no focus, in the look of Tk on X11.}
        description {The color of the highlight ring of `-highlightthickness` while the toplevel does not have the focus.}
        example {
            toplevel .hb -highlightbackground white
            .hb cget -highlightbackground
        } white
        error {toplevel .hb2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the toplevel has the focus, in the look of Tk on X11.}
        description {The color of the highlight ring of `-highlightthickness` while the toplevel has the focus.}
        example {
            toplevel .hc -highlightcolor blue
            .hc cget -highlightcolor
        } blue
        error {toplevel .hc2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 0
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the toplevel that shows the focus. The modern theme draws the focus with the stylesheet, so it stores the value with no effect on the size.
        }
        example {
            toplevel .ht -highlightthickness 4
            .ht cget -highlightthickness
        } 4
        error {toplevel .ht2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS}
    }
    option -menu {
        value MENU
        type {menu path}
        default {}
        dbname menu
        dbclass Menu
        summary {A menu widget to show as the menu bar of the window.}
        description {
            The path of a `menu` widget, which the window shows as its menu bar. An empty value shows no menu bar. ztk stores the path with no check that the menu exists, so a menu can come later.
        }
        noerrors {ztk stores each path with no check.}
        example {
            menu .bar
            .bar add command -label Quit
            toplevel .mb -menu .bar
            .mb cget -menu
        } .bar
    }
    option -padx {
        value DISTANCE
        type {screen distance}
        default 0
        dbname padX
        dbclass Pad
        summary {The space at the left and the right of the children of the toplevel.}
        description {
            Space inside the border at the left and the right, which the geometry manager of the children leaves free. A toplevel of a fixed `-width` keeps that width.
        }
        example {
            toplevel .px -padx 10
            .px cget -padx
        } 10
        error {toplevel .px2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS}
    }
    option -pady {
        value DISTANCE
        type {screen distance}
        default 0
        dbname padY
        dbclass Pad
        summary {The space above and below the children of the toplevel.}
        description {Space inside the border above and below, which the geometry manager of the children leaves free.}
        example {
            toplevel .py -pady 6
            .py cget -pady
        } 6
        error {toplevel .py2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS}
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
            toplevel .re -relief groove -bd 2
            .re cget -relief
        } groove
        error {toplevel .re2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -screen {
        value SCREEN
        type {screen name}
        default {}
        dbname screen
        dbclass Screen
        summary {The display of the window in Tk on X11, set only when the toplevel is made.}
        description {
            In Tk on X11, the display and the screen of the window, such as `:0.1`. An empty value uses the screen of the parent. ztk stores the value for `cget`, and its windows are on the screen of the application.
        }
        example {
            toplevel .sc -screen {}
            .sc cget -screen
        } {}
        error {
            toplevel .sc2
            .sc2 configure -screen :0
        } {can't modify -screen option after widget is created} NONE
    }
    option -takefocus {
        value VALUE
        type {boolean, empty, or script}
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the toplevel.}
        description {
            `1` puts the toplevel in the order of the Tab key, and `0`, the default of a toplevel, leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            toplevel .tf -takefocus 1
            .tf cget -takefocus
        } 1
    }
    option -use {
        value WINDOW
        type {window id}
        default {}
        dbname use
        dbclass Use
        summary {A window of another application to put the toplevel in, set only when the toplevel is made.}
        description {
            In Tk, the id of a container window, such as a frame with `-container 1`, and the toplevel becomes its content. An empty value makes a window of its own. ztk stores the value for `cget`.
        }
        example {
            toplevel .us
            .us cget -use
        } {}
        error {
            toplevel .us2
            .us2 configure -use 0x1
        } {can't modify -use option after widget is created} NONE
    }
    option -visual {
        value VISUAL
        type {visual name}
        default {}
        dbname visual
        dbclass Visual
        summary {The visual of the toplevel in Tk on X11, set only when the toplevel is made.}
        description {
            In Tk on X11, the visual class of the toplevel, such as `truecolor`, or `default` and `best`. An empty value uses the visual of the parent. ztk stores the value for `cget`.
        }
        example {
            toplevel .vi -visual default
            .vi cget -visual
        } default
        error {
            toplevel .vi2
            .vi2 configure -visual best
        } {can't modify -visual option after widget is created} NONE
    }
    option -width {
        value DISTANCE
        type {screen distance}
        default 0
        dbname width
        dbclass Width
        summary {The width of the toplevel, when no geometry manager of its children sets it.}
        description {
            The width of the toplevel. 0 is no width of its own. A toplevel with children in `pack` or `grid` gets the width that they need, unless the propagation of its geometry manager is off.
        }
        example {
            toplevel .wi -width 50 -padx 10
            winfo reqwidth .wi
        } 50
        error {toplevel .wi2 -width x} {bad screen distance "x"} {TK VALUE PIXELS}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the toplevel.}
        description {
            Gives the value of OPTION, with its full name. With no value from the script, the value is the value of the theme or the default of the option database. A short form such as `-bg` works.
        }
        returns {The value of the option.}
        see {{toplevel configure}}
        example {
            toplevel .cg -relief sunken
            .cg cget -relief
        } sunken
        error {toplevel .cg2; .cg2 cget -nope} {unknown option "-nope"} {TK LOOKUP OPTION -nope}
        error {toplevel .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the toplevel.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error. `-class`, `-colormap`, `-container`, `-screen`, `-use`, and `-visual` give an error here.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{toplevel cget}}
        example {
            toplevel .cf -relief raised
            .cf configure -relief
        } {-relief relief Relief flat raised}
        example {
            toplevel .cf2
            llength [.cf2 configure]
        } 21
        error {toplevel .cf3; .cf3 configure -relief raised -width} {value for "-width" missing} {TK VALUE_MISSING}
        error {toplevel .cf4; .cf4 nope} {bad option "nope": must be cget or configure} {TCL LOOKUP INDEX option nope}
    }
}
