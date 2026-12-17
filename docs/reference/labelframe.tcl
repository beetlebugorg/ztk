# The widget reference: labelframe. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command labelframe {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {labelframe PATHNAME ?OPTION VALUE ...?}
    summary {Makes a labelframe: a frame with a border and a label in the border.}
    description {
        Makes a labelframe widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A labelframe is a frame that draws a border with a label in a gap of the border. The label is the text of `-text`, or the widget of `-labelwidget`. A script puts other widgets inside it with a geometry manager, such as `pack` or `grid`.

        The parent of PATHNAME must exist, and PATHNAME must not. A labelframe is a `Labelframe` in CSS and for the option database, unless `-class` gives it another class. `ztk::class` gives it a style class for a stylesheet.

        `-class`, `-colormap`, `-container`, and `-visual` take a value only at the creation of the labelframe. `configure` of one of them gives an error.
    }
    returns {PATHNAME.}
    difference {`-container`, `-highlightbackground`, and `-highlightcolor` are stored with no effect. `-colormap` and `-visual` are checked as in Tk and have no effect: ztk draws in true color only, so a visual class such as `pseudocolor` gives `couldn't find an appropriate visual`, and a colormap of a window is not checked against its visual. `-highlightthickness` has no effect on the size.}
    difference {The theme gives the border and the padding, so the size of a labelframe differs from Tk. The default `-borderwidth` is 0, and in Tk 8.6.16 it is 2.}
    see {frame label checkbutton {labelframe configure}}
    example {
        labelframe .shipping -text Shipping
        radiobutton .shipping.fast -text Fast -variable speed -value fast
        pack .shipping.fast -anchor w
        winfo children .shipping
    } .shipping.fast
    example {
        labelframe .notes -text Notes -labelanchor n
        .notes cget -labelanchor
    } n
    example {winfo class [labelframe .go]} Labelframe
    error {labelframe .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        labelframe .twice
        labelframe .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {labelframe .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {labelframe} {wrong # args: should be "labelframe pathName ?-option value ...?"} {TCL WRONGARGS}
    option -borderwidth {
        look {0 1 4} -with {-text Name -width 120 -height 50}
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the labelframe.}
        description {
            The width of the border around the labelframe. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            labelframe .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {labelframe .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {labelframe .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -class {
        value TEXT
        type string
        default Labelframe
        dbname class
        dbclass Class
        summary {The class of the labelframe for the option database and for `bind`.}
        description {
            The class name that `winfo class` gives. The option database and the bindings of the class use it. Set it only at the creation of the labelframe.
        }
        example {
            labelframe .class -class Panel
            winfo class .class
        } Panel
        error {labelframe .class2; .class2 configure -class Other} {can't modify -class option after widget is created} {TK FRAME CREATE_ONLY}
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-text Name -width 120 -height 50}
        value FONT
        type font
        default TkDefaultFont
        dbname font
        dbclass Font
        summary {The font of the label text.}
        description {
            A font name, such as `TkDefaultFont`, or a font description, such as `{Helvetica 12 bold}`. A family that does not exist falls back to a font of the system.
        }
        example {
            labelframe .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {labelframe .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {labelframe .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -foreground {
        look {#b91c1c #2563eb} -with {-text Name -width 120 -height 50}
        value COLOR
        type color
        default {#000000}
        dbname foreground
        dbclass Foreground
        summary {The color of the label text.}
        description {
            The color of the text of `-text`. `-fg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            labelframe .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {labelframe .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -labelanchor {
        look {nw n ne sw s se} -with {-text Name -width 120 -height 50}
        value WORD
        type labelanchor
        default nw
        dbname labelAnchor
        dbclass LabelAnchor
        summary {The place of the label on the border.}
        description {
            The first letter is the side of the border, and a second letter is the end of that side. For example, `nw` puts the label at the left end of the top side, and `wn` puts it at the top end of the left side. `n`, `e`, `s`, and `w` put the label at the middle of that side.
        }
        values {e en es n ne nw s se sw w wn ws}
        example {
            labelframe .labelanchor -labelanchor e
            .labelanchor cget -labelanchor
        } e
        error {labelframe .labelanchor2 -labelanchor bogus} {bad labelanchor "bogus": must be e, en, es, n, ne, nw, s, se, sw, w, wn, or ws} {TCL LOOKUP INDEX labelanchor bogus}
    }
    option -labelwidget {
        value PATHNAME
        type {widget path name}
        default {}
        dbname labelWidget
        dbclass LabelWidget
        summary {A widget to show in place of the label text.}
        description {
            The labelframe shows the widget, such as a `checkbutton`, in the gap of its border in place of `-text`. The widget must exist when the option is set.
        }
        example {
            checkbutton .labelwidgetcb -text Enable
            labelframe .labelwidget -labelwidget .labelwidgetcb
            list [.labelwidget cget -labelwidget] [winfo manager .labelwidgetcb]
        } {.labelwidgetcb labelframe}
        noerrors {ztk stores each value with no check. Tk 8.6.16 gives an error for a widget that does not exist.}
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-text Name -borderwidth 4 -width 120 -height 50} -note {The modern theme draws each relief but `flat` with the same border.}
        value RELIEF
        type relief
        default groove
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. The theme draws the border, and the CSS of the theme can give a relief its own look with `border-style`.
        }
        values {flat groove raised ridge solid sunken}
        example {
            labelframe .relief -relief flat
            .relief cget -relief
        } flat
        error {labelframe .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -text {
        look {Name {Full name}} -with {-width 120 -height 50}
        value TEXT
        type string
        default {}
        dbname text
        dbclass Text
        summary {The text of the label at the border of the labelframe.}
        description {
            The labelframe shows the text in a gap of its border, at the place of `-labelanchor`. With `-labelwidget`, the widget replaces the text.
        }
        example {
            labelframe .text -text Options
            .text cget -text
        } Options
        noerrors {Each string is a valid text.}
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-text Name -width 120 -height 50}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the labelframe.}
        description {
            The color that fills the labelframe. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            labelframe .background -background {#336699}
            .background cget -background
        } {#336699}
        error {labelframe .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
        example {
            labelframe .background3 -background {}
            .background3 cget -background
        } {} -note {An empty value draws no background and no border.}
    }
    option -colormap {
        value TEXT
        type string
        default {}
        dbname colormap
        dbclass Colormap
        summary {The colormap of the labelframe, a feature of X11.}
        description {
            In Tk on X11, `new` gives the labelframe a colormap of its own. Set it only at the creation of the labelframe. ztk checks that a window name exists, and the value has no effect.
        }
        example {
            labelframe .colormap -colormap new
            .colormap cget -colormap
        } new
        error {labelframe .colormap2; .colormap2 configure -colormap new} {can't modify -colormap option after widget is created} {TK FRAME CREATE_ONLY}
        error {labelframe .colormap3 -colormap nowin} {bad window path name "nowin"} {TK LOOKUP WINDOW nowin}
    }
    option -container {
        value BOOLEAN
        type boolean
        default 0
        dbname container
        dbclass Container
        summary {Whether the labelframe holds the window of another application, a feature of X11.}
        description {
            In Tk, a container holds an embedded window of another application. Set it only at the creation of the labelframe. ztk stores the value with no effect.
        }
        example {
            labelframe .container -container 0
            .container cget -container
        } 0
        error {labelframe .container2; .container2 configure -container 1} {can't modify -container option after widget is created} {TK FRAME CREATE_ONLY}
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the labelframe.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            labelframe .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {labelframe .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -height {
        look {30 60} -with {-text Name -width 120}
        value DISTANCE
        type {screen distance}
        default 0
        dbname height
        dbclass Height
        summary {The height that the labelframe asks for.}
        description {
            With a geometry manager inside the labelframe, such as `pack` or `grid`, the size of the children sets the size of the labelframe, and this option has an effect only after `pack propagate` or `grid propagate` is off. 0 asks for no height.
        }
        example {
            labelframe .height -height 4
            .height cget -height
        } 4
        error {labelframe .height2 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {labelframe .height2 -height x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the labelframe has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the labelframe does not have the focus. ztk stores the value with no effect.
        }
        example {
            labelframe .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {labelframe .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the labelframe has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the labelframe has the focus. ztk stores the value with no effect.
        }
        example {
            labelframe .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {labelframe .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 0
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the labelframe that shows the focus. The modern theme stores the value with no effect on the size.
        }
        example {
            labelframe .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {labelframe .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {labelframe .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -padx {
        value DISTANCE
        type {screen distance}
        default 0
        dbname padX
        dbclass Pad
        summary {The space between the left and the right sides of the labelframe and its children.}
        description {
            The geometry managers put the children inside this space. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            labelframe .padx -padx 4
            .padx cget -padx
        } 4
        error {labelframe .padx2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {labelframe .padx2 -padx x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -pady {
        value DISTANCE
        type {screen distance}
        default 0
        dbname padY
        dbclass Pad
        summary {The space between the top and the bottom of the labelframe and its children.}
        description {
            The geometry managers put the children inside this space. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            labelframe .pady -pady 4
            .pady cget -pady
        } 4
        error {labelframe .pady2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {labelframe .pady2 -pady x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -takefocus {
        value TEXT
        type string
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the labelframe.}
        description {
            `1` puts the labelframe in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            labelframe .takefocus -takefocus 1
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
        summary {The visual of the labelframe, a feature of X11.}
        description {
            In Tk on X11, the visual sets the color model of the window. Set it only at the creation of the labelframe. ztk checks the value as Tk does and draws in true color: a class such as `pseudocolor` or `grayscale` is an error, and `truecolor`, `directcolor`, `best`, `default`, a visual ID, or a window are accepted. `directcolor`, the ID `0x22`, or a window with that visual makes `winfo visual` give `directcolor`. The drawing does not change.
        }
        example {
            labelframe .visual -visual {}
            .visual cget -visual
        } {}
        error {labelframe .visual2; .visual2 configure -visual best} {can't modify -visual option after widget is created} {TK FRAME CREATE_ONLY}
        error {labelframe .visual3 -visual pseudocolor} {couldn't find an appropriate visual} {TK VISUAL INAPPROPRIATE}
        error {labelframe .visual4 -visual weird} {unknown or ambiguous visual name "weird": class must be best, directcolor, grayscale, greyscale, pseudocolor, staticcolor, staticgray, staticgrey, truecolor, or default} {TK LOOKUP VISUAL weird}
    }
    option -width {
        look {60 120} -with {-text Name -height 50}
        value DISTANCE
        type {screen distance}
        default 0
        dbname width
        dbclass Width
        summary {The width that the labelframe asks for.}
        description {
            With a geometry manager inside the labelframe, such as `pack` or `grid`, the size of the children sets the size of the labelframe, and this option has an effect only after `pack propagate` or `grid propagate` is off. 0 asks for no width.
        }
        example {
            labelframe .width -width 4
            .width cget -width
        } 4
        error {labelframe .width2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {labelframe .width2 -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the labelframe.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{labelframe configure}}
        example {
            labelframe .cg -text Options
            .cg cget -text
        } Options
        error {labelframe .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {labelframe .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the labelframe.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{labelframe cget}}
        example {
            labelframe .cf -text Options
            .cf configure -text
        } {-text text Text {} Options}
        example {
            labelframe .cf2
            llength [.cf2 configure]
        } 24
        error {labelframe .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {labelframe .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
