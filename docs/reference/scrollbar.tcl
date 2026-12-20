# The widget reference: scrollbar. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command scrollbar {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {scrollbar PATHNAME ?OPTION VALUE ...?}
    summary {Makes a scrollbar: a bar with a slider that scrolls the view of another widget.}
    description {
        Makes a scrollbar widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A scrollbar and a scrollable widget, such as a `listbox` or a `text`, work as a pair:

        - The `-yscrollcommand` (or `-xscrollcommand`) of the widget calls `set` of the scrollbar with the visible part of the content. The slider then shows that part.
        - The `-command` of the scrollbar calls `yview` (or `xview`) of the widget when the user drags the slider or clicks the trough.

        The parent of PATHNAME must exist, and PATHNAME must not. A scrollbar is a `Scrollbar` in CSS and for the option database, and `ztk::class` gives it a style class for a stylesheet. The default `-orient` is `vertical`.

        The modern scrollbar has a trough and a slider, and no arrows. In the themes of Tk (`classic`, `default`, `clam`, and `alt`), it has the look of Tk on X11: an arrow at each end, a square of `-width` and 1 pixel longer, and the trough between them.
    }
    returns {PATHNAME.}
    difference {The modern scrollbar has no arrows, so `identify` never gives `arrow1` or `arrow2`, and `fraction` and `delta` count from the ends of the trough. As in Tk, they divide by the length of the trough less 1. In the themes of Tk, the scrollbar has the arrows of Tk.}
    difference {A new scrollbar gives `0.0 1.0` for `get`. Tk 8.6.16 gives `0 0 0 0`, the form of four numbers.}
    difference {A press on the trough moves one step. Holding the button does not repeat, so `-repeatdelay` and `-repeatinterval` have no effect.}
    difference {An error of a widget command has the `-errorcode` `NONE`, and the error of a bad value of `-orient`, `-relief`, `-activerelief`, `-jump`, or a distance has another code than in Tk 8.6.16, such as `TCL LOOKUP INDEX orientation bogus` for `TK VALUE ORIENTATION`.}
    difference {`-activerelief`, `-elementborderwidth`, `-troughcolor`, `-highlightbackground`, and `-highlightcolor` are stored with no effect.}
    see {listbox entry scale {scrollbar set} {scrollbar configure}}
    binding <Button-1> {A press on the thumb starts a drag. A press on an arrow scrolls one unit, and a press on the trough scrolls one page, toward the press.}
    binding <B1-Motion> {During a drag, the thumb follows the pointer, and the scrollbar runs `-command` with `moveto`.}
    binding <ButtonRelease-1> {Ends the drag.}
    binding <Button-2> {Moves the center of the thumb to the pointer.}
    binding <MouseWheel> {Scrolls a vertical scrollbar, 4 units for each step of the wheel. With Shift, the wheel scrolls a horizontal scrollbar. In Tcl 9.1, as in Tk 9.1, a step scrolls 3 units, and the wheel with or without Shift scrolls a scrollbar of either axis.}
    binding <Key-Up> {Scrolls a vertical scrollbar one unit up. Down scrolls one unit down, and Left and Right do the same for a horizontal scrollbar.}
    binding <Control-Key-Up> {Scrolls a vertical scrollbar one page up. Control-Down, Control-Left, and Control-Right scroll one page.}
    binding <Key-Prior> {Scrolls one page back. Next scrolls one page forward.}
    binding <Key-Home> {Runs `-command` with `moveto 0`.}
    binding <Key-End> {Runs `-command` with `moveto 1`.}
    example {
        text .doc -wrap none -yscrollcommand {.vbar set} -xscrollcommand {.hbar set}
        scrollbar .vbar -orient vertical -command {.doc yview}
        scrollbar .hbar -orient horizontal -command {.doc xview}
        grid .doc .vbar -sticky news
        grid .hbar -sticky ew
        grid rowconfigure . 0 -weight 1
        grid columnconfigure . 0 -weight 1
        .doc insert end [string repeat "a long line of text\n" 60]
        update
        lindex [.vbar get] 0
    } 0.0 -note {A text with a bar on its right and a bar below it: the common layout. The text shows its first lines, so the slider starts at 0.}
    example {winfo class [scrollbar .go]} Scrollbar
    error {scrollbar .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        scrollbar .twice
        scrollbar .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {scrollbar .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {scrollbar} {wrong # args: should be "scrollbar pathName ?-option value ...?"} {TCL WRONGARGS}
    option -activebackground {
        value COLOR
        type color
        default {#ececec}
        dbname activeBackground
        dbclass Foreground
        summary {The background color of the active state, in the look of Tk on X11.}
        description {
            The color of the slider while the pointer is over it. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            scrollbar .activebackground -activebackground {#336699}
            .activebackground cget -activebackground
        } {#336699}
        error {scrollbar .activebackground2 -activebackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -activerelief {
        value RELIEF
        type relief
        default raised
        dbname activeRelief
        dbclass Relief
        summary {The relief of the active element.}
        description {
            In Tk, the element of `activate` has this 3-D look. ztk stores the value with no effect.
        }
        values {flat groove raised ridge solid sunken}
        example {
            scrollbar .activerelief -activerelief groove
            .activerelief cget -activerelief
        } groove
        error {scrollbar .activerelief2 -activerelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TK VALUE RELIEF} -tcl 8.6
        error {scrollbar .activerelief2 -activerelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy} -tcl 9.1
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-orient horizontal}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the scrollbar.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            scrollbar .background -background {#336699}
            .background cget -background
        } {#336699}
        error {scrollbar .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        look {0 1 4} -with {-orient horizontal -relief solid}
        value DISTANCE
        type {screen distance}
        default 1
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the scrollbar.}
        description {
            The width of the border around the scrollbar. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            scrollbar .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {scrollbar .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {scrollbar .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -command {
        value PREFIX
        type script
        default {}
        dbname command
        dbclass Command
        summary {The command prefix that the scrollbar calls to scroll its widget.}
        description {
            When the user drags the slider or clicks the trough, the scrollbar adds the words of the change and runs the command at the global level. The words are `moveto FRACTION`, or `scroll N units` or `scroll N pages`. These are the arguments of `xview` and `yview` of a scrollable widget, so the usual value is `{.list yview}` for a listbox `.list`.
        }
        example {
            scrollbar .command -command {set ::done 1}
            .command cget -command
        } {set ::done 1}
        noerrors {ztk stores each prefix with no check.}
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the scrollbar.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            scrollbar .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {scrollbar .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -elementborderwidth {
        value DISTANCE
        type {screen distance}
        default -1
        dbname elementBorderWidth
        dbclass BorderWidth
        summary {The width of the borders of the slider and the arrows.}
        description {
            In Tk, the slider and the arrows have a 3-D border of this width, and -1 uses `-borderwidth`. ztk stores the value with no effect.
        }
        example {
            scrollbar .elementborderwidth -elementborderwidth 4
            .elementborderwidth cget -elementborderwidth
        } 4
        error {scrollbar .elementborderwidth2 -elementborderwidth x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {scrollbar .elementborderwidth2 -elementborderwidth x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the scrollbar has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the scrollbar does not have the focus. ztk stores the value with no effect.
        }
        example {
            scrollbar .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {scrollbar .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the scrollbar has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the scrollbar has the focus. ztk stores the value with no effect.
        }
        example {
            scrollbar .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {scrollbar .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 0
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the scrollbar that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            scrollbar .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {scrollbar .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {scrollbar .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -jump {
        value BOOLEAN
        type boolean
        default 0
        dbname jump
        dbclass Jump
        summary {Whether a drag of the slider scrolls only at the release of the button.}
        description {
            With a false value, the scrollbar runs `-command` at each move of a drag. With a true value, it runs `-command` once, at the release.
        }
        example {
            scrollbar .jump -jump 1
            .jump cget -jump
        } 1
        error {scrollbar .jump2 -jump maybe} {expected boolean value but got "maybe"} {TCL VALUE BOOLEAN} -tcl 8.6
        error {scrollbar .jump2 -jump maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -orient {
        look {vertical horizontal}
        value WORD
        type orientation
        default vertical
        dbname orient
        dbclass Orient
        summary {The direction of the scrollbar: horizontal or vertical.}
        description {
            The scrollbar lies along this direction.
        }
        values {vertical horizontal}
        example {
            scrollbar .orient -orient horizontal
            .orient cget -orient
        } horizontal
        error {scrollbar .orient2 -orient bogus} {bad orientation "bogus": must be vertical or horizontal} {TK VALUE ORIENTATION} -tcl 8.6
        error {scrollbar .orient2 -orient bogus} {bad orientation "bogus": must be vertical or horizontal} {TCL LOOKUP INDEX orientation bogus} -tcl 9.1
    }
    option -relief {
        look {flat raised sunken solid} -with {-orient horizontal -borderwidth 2}
        value RELIEF
        type relief
        default sunken
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. The theme draws the border, and the CSS of the theme can give a relief its own look with `border-style`.
        }
        values {flat groove raised ridge solid sunken}
        example {
            scrollbar .relief -relief groove
            .relief cget -relief
        } groove
        error {scrollbar .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TK VALUE RELIEF} -tcl 8.6
        error {scrollbar .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy} -tcl 9.1
    }
    option -repeatdelay {
        value N
        type integer
        default 300
        dbname repeatDelay
        dbclass RepeatDelay
        summary {The time in milliseconds before a held button starts to repeat.}
        description {
            In Tk, a press that is held on an arrow or the trough repeats its action after this delay. ztk stores the value with no effect: a press moves one step.
        }
        example {
            scrollbar .repeatdelay -repeatdelay 5
            .repeatdelay cget -repeatdelay
        } 5
        error {scrollbar .repeatdelay2 -repeatdelay x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {scrollbar .repeatdelay2 -repeatdelay x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -repeatinterval {
        value N
        type integer
        default 100
        dbname repeatInterval
        dbclass RepeatInterval
        summary {The time in milliseconds between two repeats of a held button.}
        description {
            In Tk, a held press repeats its action at this interval. ztk stores the value with no effect.
        }
        example {
            scrollbar .repeatinterval -repeatinterval 5
            .repeatinterval cget -repeatinterval
        } 5
        error {scrollbar .repeatinterval2 -repeatinterval x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {scrollbar .repeatinterval2 -repeatinterval x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -takefocus {
        value TEXT
        type string
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the scrollbar.}
        description {
            `1` puts the scrollbar in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            scrollbar .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -troughcolor {
        value COLOR
        type color
        default {#b3b3b3}
        dbname troughColor
        dbclass Background
        summary {The color of the trough, in the look of Tk on X11.}
        description {
            The color of the long area that the slider moves in. ztk stores the value with no effect.
        }
        example {
            scrollbar .troughcolor -troughcolor {#336699}
            .troughcolor cget -troughcolor
        } {#336699}
        error {scrollbar .troughcolor2 -troughcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -width {
        look {8 15 30} -with {-orient horizontal}
        value DISTANCE
        type {screen distance}
        default 11
        dbname width
        dbclass Width
        summary {The width of the short side of the scrollbar.}
        description {
            The size of the scrollbar across its `-orient` direction. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            scrollbar .width -width 4
            .width cget -width
        } 4
        error {scrollbar .width2 -width x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {scrollbar .width2 -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand activate {
        synopsis {PATHNAME activate ?ELEMENT?}
        summary {Gives or sets the active element of the scrollbar.}
        description {
            With ELEMENT, makes that element active: `arrow1`, `slider`, or `arrow2`. Another value makes no element active. With no argument, gives the active element, or an empty string. The bindings of the scrollbar set the active element when the pointer moves over it.
        }
        returns {The active element with no argument, else an empty string.}
        see {{scrollbar identify}}
        example {
            scrollbar .ac
            .ac activate slider
            .ac activate
        } slider
        example {
            scrollbar .ac2
            .ac2 activate trough1
            .ac2 activate
        } {} -note {A trough cannot be active.}
        error {scrollbar .ac3; .ac3 activate a b} {wrong # args: should be ".ac3 activate element"} {TCL WRONGARGS}
    }

    subcommand delta {
        synopsis {PATHNAME delta DX DY}
        summary {Gives the change of the fraction for a move of the slider by a distance.}
        description {
            Gives the change of the first fraction of `set` when the slider moves by DX pixels (a horizontal scrollbar) or DY pixels (a vertical scrollbar). The bindings use it in a drag.
        }
        returns {A number.}
        see {{scrollbar fraction}}
        example {
            scrollbar .de
            pack .de -fill y
            update
            expr {[.de delta 0 10] > 0}
        } 1
        error {scrollbar .de2; .de2 delta 1} {wrong # args: should be ".de2 delta xDelta yDelta"} {TCL WRONGARGS}
    }

    subcommand fraction {
        synopsis {PATHNAME fraction X Y}
        summary {Gives the fraction of the trough at a point.}
        description {
            Gives a number from 0 to 1: the place of the point X,Y along the trough, where 0 is the start and 1 is the end. X and Y are in pixels from the corner of the scrollbar.
        }
        returns {A number from 0 to 1.}
        see {{scrollbar delta}}
        example {
            scrollbar .fr
            pack .fr -fill y
            update
            .fr fraction 0 0
        } 0.0
        error {scrollbar .fr2; .fr2 fraction} {wrong # args: should be ".fr2 fraction x y"} {TCL WRONGARGS}
    }

    subcommand get {
        synopsis {PATHNAME get}
        summary {Gives the values of the last `set`.}
        description {
            Gives the two fractions of the last `set`, or the four numbers of the old form of `set`.
        }
        returns {A list of two or four numbers.}
        see {{scrollbar set}}
        example {
            scrollbar .ge
            .ge set 0.25 0.5
            .ge get
        } {0.25 0.5}
        error {scrollbar .ge2; .ge2 get x} {wrong # args: should be ".ge2 get"} {TCL WRONGARGS}
    }

    subcommand identify {
        synopsis {PATHNAME identify X Y}
        summary {Gives the element of the scrollbar at a point.}
        description {
            Gives `slider`, `trough1` for the trough before the slider, `trough2` for the trough after the slider, or an empty string. X and Y are in pixels from the corner of the scrollbar.
        }
        returns {An element name, or an empty string.}
        see {{scrollbar activate}}
        example {
            scrollbar .id
            pack .id -fill y
            .id set 0.25 0.75
            update
            .id identify 5 [expr {[winfo height .id] / 2}]
        } slider
        error {scrollbar .id2; .id2 identify 1} {wrong # args: should be ".id2 identify x y"} {TCL WRONGARGS}
    }

    subcommand set {
        synopsis {PATHNAME set FIRST LAST}
        synopsis {PATHNAME set TOTAL WINDOW FIRSTUNIT LASTUNIT}
        summary {Sets the visible part of the content, which the slider shows.}
        description {
            FIRST and LAST are the fractions from 0 to 1 of the first and the last visible part of the content of the scrolled widget. The scrollbar limits each value to the range 0 to 1, and a LAST before FIRST becomes FIRST. A scrollable widget calls `set` through its `-xscrollcommand` or `-yscrollcommand`.

            The old form of four integers gives the count of units of the content, the count of visible units, and the first and the last visible unit. As in Tk, a count below 0 becomes 0, the first unit goes from 0 to the count of units, and the last unit from the first unit to the count of units. Tcl 9.1 has no old form, as in Tk 9.1.
        }
        returns {An empty string.}
        see {{scrollbar get}}
        example {
            scrollbar .se
            .se set 0.2 0.6
            .se get
        } {0.2 0.6}
        example {
            scrollbar .se2
            .se2 set 1.5 2
            .se2 get
        } {1.0 1.0}
        error {scrollbar .se3; .se3 set 1} {wrong # args: should be ".se3 set firstFraction lastFraction" or ".se3 set totalUnits windowUnits firstUnit lastUnit"} {TCL WRONGARGS} -tcl 8.6
        error {scrollbar .se3; .se3 set 1} {wrong # args: should be ".se3 set firstFraction lastFraction"} {TCL WRONGARGS} -tcl 9.1
        error {scrollbar .se4; .se4 set a b} {expected floating-point number but got "a"} {NONE}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the scrollbar.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{scrollbar configure}}
        example {
            scrollbar .cg -orient horizontal
            .cg cget -orient
        } horizontal
        error {scrollbar .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {scrollbar .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the scrollbar.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{scrollbar cget}}
        example {
            scrollbar .cf -orient horizontal
            .cf configure -orient
        } {-orient orient Orient vertical horizontal}
        example {
            scrollbar .cf2
            llength [.cf2 configure]
        } 20
        error {scrollbar .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {scrollbar .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
