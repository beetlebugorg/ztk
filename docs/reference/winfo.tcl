# The reference of the command winfo. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command winfo {
    area windows
    kind command
    since 1.0.0-beta.1
    synopsis {winfo SUBCOMMAND ?ARG ...?}
    summary {Gives facts about widgets and the screen: the size, the position, the tree, the class, and the colors.}
    description {
        Each subcommand gives one fact and changes no state. Most subcommands take the name of a widget. The size and the position of a widget come from the last layout, so call `update` first for the current values. A widget that has had no layout has the size 1x1.

        ztk has one display, with a true color visual of 24 bits and 96 pixels for each inch. The subcommands of the colormap, the visuals, and the virtual root of X11 give fixed values. `-displayof` is accepted where Tk has it, and has no effect.
    }
    see {{winfo children} {winfo exists} {winfo geometry} wm pack grid place destroy}
    difference {Some errors of `winfo` still have the `-errorcode` `NONE`, also the error of the count of arguments of a subcommand with one WINDOW. Tk 8.6.16 gives a code such as `TCL WRONGARGS` or `TK LOOKUP WINDOW`.}
    difference {`winfo visualsavailable` gives the visuals of an Xvfb screen, `truecolor` and `directcolor` of 24 bits and `truecolor` of 32 bits, on each platform. Tk 8.6.16 lists each visual of the X server.}
    difference {`winfo server` gives `ztk`, and `winfo pointerx` and `winfo pointery` give the position of the last pointer event of the application.}
    example {
        frame .f -width 40 -height 30
        pack .f
        update
        list [winfo width .f] [winfo height .f] [winfo manager .f] [winfo class .f]
    } {40 30 pack Frame}
    error {winfo} {wrong # args: should be "winfo option ?arg?"} {TCL WRONGARGS}
    error {winfo bogus} {bad option "bogus": must be cells, children, class, colormapfull, depth, geometry, height, id, ismapped, manager, name, parent, pointerx, pointery, pointerxy, reqheight, reqwidth, rootx, rooty, screen, screencells, screendepth, screenheight, screenwidth, screenmmheight, screenmmwidth, screenvisual, server, toplevel, viewable, visual, visualid, vrootheight, vrootwidth, vrootx, vrooty, width, x, y, atom, atomname, containing, interps, pathname, exists, fpixels, pixels, rgb, or visualsavailable} {TCL LOOKUP INDEX option bogus} -tcl 8.6
    error {winfo bogus} {bad option "bogus": must be cells, children, class, colormapfull, depth, geometry, height, id, ismapped, manager, name, parent, pointerx, pointery, pointerxy, reqheight, reqwidth, rootx, rooty, screen, screencells, screendepth, screenheight, screenwidth, screenmmheight, screenmmwidth, screenvisual, server, toplevel, viewable, visual, visualid, vrootheight, vrootwidth, vrootx, vrooty, width, x, y, isdark, atom, atomname, containing, interps, pathname, exists, fpixels, pixels, rgb, or visualsavailable} {TCL LOOKUP INDEX option bogus} -tcl 9.1
    error {winfo c .} {ambiguous option "c": must be cells, children, class, colormapfull, depth, geometry, height, id, ismapped, manager, name, parent, pointerx, pointery, pointerxy, reqheight, reqwidth, rootx, rooty, screen, screencells, screendepth, screenheight, screenwidth, screenmmheight, screenmmwidth, screenvisual, server, toplevel, viewable, visual, visualid, vrootheight, vrootwidth, vrootx, vrooty, width, x, y, atom, atomname, containing, interps, pathname, exists, fpixels, pixels, rgb, or visualsavailable} {TCL LOOKUP INDEX option c} -tcl 8.6
    error {winfo c .} {ambiguous option "c": must be cells, children, class, colormapfull, depth, geometry, height, id, ismapped, manager, name, parent, pointerx, pointery, pointerxy, reqheight, reqwidth, rootx, rooty, screen, screencells, screendepth, screenheight, screenwidth, screenmmheight, screenmmwidth, screenvisual, server, toplevel, viewable, visual, visualid, vrootheight, vrootwidth, vrootx, vrooty, width, x, y, isdark, atom, atomname, containing, interps, pathname, exists, fpixels, pixels, rgb, or visualsavailable} {TCL LOOKUP INDEX option c} -tcl 9.1

    subcommand atom {
        synopsis {winfo atom ?-displayof WINDOW? NAME}
        summary {Gives the number of an atom name.}
        description {An atom is a number for a name, as in X11. The same NAME gives the same number in the application. The predefined atoms of X11 have their numbers, such as 1 for `PRIMARY`, and each other name gets the next number. WINDOW of `-displayof` must be a widget.}
        returns {An integer.}
        example {expr {[winfo atom foo] == [winfo atom foo]}} {1}
        error {winfo atom a b c} {wrong # args: should be "winfo atom ?-displayof window? name"} {TCL WRONGARGS}
        option -displayof {
            type {window}
            summary {Names the window of the display, which must be a widget.}
        }
    }

    subcommand atomname {
        synopsis {winfo atomname ?-displayof WINDOW? ID}
        summary {Gives the name of an atom number.}
        description {Gives the name of a number of `winfo atom`, or of a predefined atom of X11. An ID with no atom gives an error.}
        returns {An atom name.}
        example {list [winfo atomname [winfo atom foo]] [winfo atomname 2]} {foo SECONDARY}
        error {winfo atomname 99999} {no atom exists with id "99999"} {TK LOOKUP ATOM 99999}
        option -displayof {
            type {window}
            summary {Names the window of the display.}
        }
    }

    subcommand cells {
        synopsis {winfo cells WINDOW}
        summary {Gives the count of cells in the colormap of a widget.}
        description {ztk draws with true color and has no colormap. The result is 256, the value of a true color visual of 24 bits on X11.}
        returns {An integer.}
        example {winfo cells .} {256}
        error {winfo cells} {wrong # args: should be "winfo cells window"} {TCL WRONGARGS}
        error {winfo cells .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand children {
        synopsis {winfo children WINDOW}
        summary {Gives the child widgets of a widget, in the stacking order.}
        description {The list has each child of WINDOW from the bottom of the stacking order to the top. A new child goes at the top. `raise` and `lower` change the order. The list has the toplevels whose parent is WINDOW too.}
        returns {A list of widget names.}
        example {
            frame .p
            frame .p.q
            frame .p.r
            winfo children .p
        } {.p.q .p.r}
        example {
            frame .p2
            winfo children .p2
        } {}
        error {winfo children} {wrong # args: should be "winfo children window"} {TCL WRONGARGS}
        error {winfo children .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand class {
        synopsis {winfo class WINDOW}
        summary {Gives the class of a widget.}
        description {The class names the kind of widget, such as `Button` or `Frame`, and is a tag of `bindtags`. The class of `.` is the name of the application with a capital first letter. The option `-class` of a frame or a toplevel sets the class.}
        returns {A class name.}
        example {
            button .b
            winfo class .b
        } {Button}
        example {
            frame .fc -class Panel
            winfo class .fc
        } {Panel}
        error {winfo class} {wrong # args: should be "winfo class window"} {TCL WRONGARGS}
        error {winfo class .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand colormapfull {
        synopsis {winfo colormapfull WINDOW}
        summary {Gives whether the colormap of a widget is full.}
        description {ztk has no colormap, so the result is always 0.}
        returns {0.}
        example {winfo colormapfull .} {0}
        error {winfo colormapfull} {wrong # args: should be "winfo colormapfull window"} {TCL WRONGARGS}
        error {winfo colormapfull .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand containing {
        synopsis {winfo containing ?-displayof WINDOW? ROOTX ROOTY}
        summary {Gives the widget at a point of the screen.}
        description {Gives the deepest widget of the application that contains the point ROOTX ROOTY, in coordinates of the screen. A point outside each window of the application gives an empty string.}
        returns {A widget name, or an empty string.}
        example {
            frame .f -width 40 -height 30
            pack .f
            frame .f.b -width 20 -height 10
            place .f.b -x 5 -y 6
            update
            winfo containing [winfo rootx .f.b] [winfo rooty .f.b]
        } {.f.b}
        example {winfo containing -100000 -100000} {}
        error {winfo containing 1 2 3} {wrong # args: should be "winfo containing ?-displayof window? rootX rootY"} {TCL WRONGARGS}
        error {winfo containing x 1} {expected integer but got "x"} {TCL VALUE NUMBER}
        option -displayof {
            type {window}
            summary {Names the window of the display.}
        }
    }

    subcommand depth {
        synopsis {winfo depth WINDOW}
        summary {Gives the count of bits for each pixel of a widget.}
        description {ztk draws with 24 bits of color for each pixel.}
        returns {An integer.}
        example {winfo depth .} {24}
        error {winfo depth} {wrong # args: should be "winfo depth window"} {TCL WRONGARGS}
        error {winfo depth .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand exists {
        synopsis {winfo exists WINDOW}
        summary {Gives whether a widget exists.}
        description {1 when WINDOW is the name of a widget of the application. Any other string gives 0, also an image name or an empty string.}
        returns {0 or 1.}
        example {
            frame .ex
            list [winfo exists .ex] [winfo exists .nope] [winfo exists {}]
        } {1 0 0}
        error {winfo exists} {wrong # args: should be "winfo exists window"} {TCL WRONGARGS}
    }

    subcommand fpixels {
        synopsis {winfo fpixels WINDOW DISTANCE}
        summary {Gives a screen distance in pixels.}
        description {DISTANCE is a number of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points. ztk has 96 pixels for each inch. The result has the form of a floating-point number, and ztk rounds it to an integer.}
        returns {A floating-point number.}
        example {winfo fpixels . 1i} {96.0}
        example {winfo fpixels . 1.4} {1.4}
        error {winfo fpixels . x} {bad screen distance "x"} NONE -tcl 8.6
        error {winfo fpixels . x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand geometry {
        synopsis {winfo geometry WINDOW}
        summary {Gives the size and the position of a widget, in the form WIDTHxHEIGHT+X+Y.}
        description {The position is relative to the parent of the widget, or to the screen for a toplevel. A widget that has had no layout gives `1x1+0+0`. Call `update` first for the current values.}
        returns {A geometry string.}
        example {
            frame .f -width 40 -height 30
            pack .f
            frame .f.b -width 20 -height 10
            place .f.b -x 5 -y 6
            update
            winfo geometry .f.b
        } 20x10+5+6
        example {
            frame .g1
            winfo geometry .g1
        } {1x1+0+0}
        error {winfo geometry} {wrong # args: should be "winfo geometry window"} {TCL WRONGARGS}
        error {winfo geometry .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand height {
        synopsis {winfo height WINDOW}
        summary {Gives the height of a widget in pixels.}
        description {The height that the geometry manager gave the widget at the last layout. A widget that has had no layout gives 1. Call `update` first for the current value.}
        returns {An integer.}
        example {
            frame .h -height 30 -width 10
            pack .h
            update
            winfo height .h
        } {30}
        error {winfo height} {wrong # args: should be "winfo height window"} {TCL WRONGARGS}
        error {winfo height .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand id {
        synopsis {winfo id WINDOW}
        summary {Gives the identifier of the platform for a widget.}
        description {A hexadecimal number that is unique in the application. `winfo pathname` gives the widget of an identifier.}
        returns {A hexadecimal string such as `0xa02e60`.}
        example {
            frame .i
            string match 0x* [winfo id .i]
        } {1}
        error {winfo id} {wrong # args: should be "winfo id window"} {TCL WRONGARGS}
        error {winfo id .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand interps {
        synopsis {winfo interps ?-displayof WINDOW?}
        summary {Gives the names of the applications on the display.}
        description {On the headless backend of Linux, the apps with the same folder in `ZTK_HEADLESS_DISPLAY` share one display, and the list has the name of each of them. On each other display the list has only the name of this application.}
        returns {A list of names.}
        example {expr {[winfo name .] in [winfo interps]}} {1}
        error {winfo interps a b} {wrong # args: should be "winfo interps ?-displayof window?"} {TCL WRONGARGS}
        option -displayof {
            type {window}
            summary {Names the window of the display.}
        }
    }

    subcommand ismapped {
        synopsis {winfo ismapped WINDOW}
        summary {Gives whether a widget is mapped.}
        description {1 when a geometry manager shows the widget and its parent is mapped, after `update`. A widget that no geometry manager shows gives 0.}
        returns {0 or 1.}
        example {
            frame .m
            pack .m
            update
            winfo ismapped .m
        } {1}
        example {
            frame .m2
            winfo ismapped .m2
        } {0}
        error {winfo ismapped} {wrong # args: should be "winfo ismapped window"} {TCL WRONGARGS}
        error {winfo ismapped .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand manager {
        synopsis {winfo manager WINDOW}
        summary {Gives the geometry manager of a widget.}
        description {The result is `pack`, `grid`, `place`, or the name of another manager, such as `wm` for a toplevel. A widget with no manager gives an empty string.}
        returns {A name, or an empty string.}
        example {
            frame .mg
            pack .mg
            frame .mg2
            list [winfo manager .mg] [winfo manager .mg2] [winfo manager .]
        } {pack {} wm}
        error {winfo manager} {wrong # args: should be "winfo manager window"} {TCL WRONGARGS}
        error {winfo manager .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand name {
        synopsis {winfo name WINDOW}
        summary {Gives the last part of the path name of a widget.}
        description {For `.`, the result is the name of the application.}
        returns {A name.}
        example {
            frame .n1
            frame .n1.inner
            winfo name .n1.inner
        } {inner}
        error {winfo name} {wrong # args: should be "winfo name window"} {TCL WRONGARGS}
        error {winfo name .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand parent {
        synopsis {winfo parent WINDOW}
        summary {Gives the parent of a widget.}
        description {The result is the path name of the parent. `.` has no parent and gives an empty string.}
        returns {A widget name, or an empty string.}
        example {
            frame .pa
            frame .pa.ch
            list [winfo parent .pa.ch] [winfo parent .]
        } {.pa {}}
        error {winfo parent} {wrong # args: should be "winfo parent window"} {TCL WRONGARGS}
        error {winfo parent .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand pathname {
        synopsis {winfo pathname ?-displayof WINDOW? ID}
        summary {Gives the widget of an identifier of `winfo id`.}
        description {ID is a value of `winfo id`. An ID of no widget of the application gives an error.}
        returns {A widget name.}
        example {
            frame .pn
            winfo pathname [winfo id .pn]
        } {.pn}
        error {winfo pathname 0x1} {window id "0x1" doesn't exist in this application} {TK LOOKUP WINDOW 0x1} -tcl 8.6
        error {winfo pathname 0x1} {window id "0x1" does not exist in this application} {TK LOOKUP WINDOW 0x1} -tcl 9.1
        option -displayof {
            type {window}
            summary {Names the window of the display.}
        }
    }

    subcommand pixels {
        synopsis {winfo pixels WINDOW DISTANCE}
        summary {Gives a screen distance in whole pixels.}
        description {The same as `winfo fpixels`, rounded to the nearest integer.}
        returns {An integer.}
        example {winfo pixels . 1i} {96}
        example {winfo pixels . 2.6} {3}
        error {winfo pixels . x} {bad screen distance "x"} NONE -tcl 8.6
        error {winfo pixels . x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
        error {winfo pixels .nope 1} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand pointerx {
        synopsis {winfo pointerx WINDOW}
        summary {Gives the x position of the pointer on the screen.}
        description {The position comes from the last pointer event of the application. ztk does not read the pointer of the platform at other times. With no pointer event, the result is 0.}
        returns {An integer.}
        example {string is integer [winfo pointerx .]} {1}
        error {winfo pointerx} {wrong # args: should be "winfo pointerx window"} {TCL WRONGARGS}
        error {winfo pointerx .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand pointerxy {
        synopsis {winfo pointerxy WINDOW}
        summary {Gives the x and the y position of the pointer on the screen.}
        description {The same values as `winfo pointerx` and `winfo pointery`, in one list.}
        returns {A list of two integers.}
        example {llength [winfo pointerxy .]} {2}
        error {winfo pointerxy} {wrong # args: should be "winfo pointerxy window"} {TCL WRONGARGS}
        error {winfo pointerxy .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand pointery {
        synopsis {winfo pointery WINDOW}
        summary {Gives the y position of the pointer on the screen.}
        description {The position comes from the last pointer event of the application. With no pointer event, the result is 0.}
        returns {An integer.}
        example {string is integer [winfo pointery .]} {1}
        error {winfo pointery} {wrong # args: should be "winfo pointery window"} {TCL WRONGARGS}
        error {winfo pointery .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand reqheight {
        synopsis {winfo reqheight WINDOW}
        summary {Gives the height that a widget asks for, in pixels.}
        description {The height that the widget needs for its content and its options, such as `-height`. A geometry manager can give the widget another height.}
        returns {An integer.}
        example {
            frame .rh -height 25
            winfo reqheight .rh
        } {25}
        error {winfo reqheight} {wrong # args: should be "winfo reqheight window"} {TCL WRONGARGS}
        error {winfo reqheight .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand reqwidth {
        synopsis {winfo reqwidth WINDOW}
        summary {Gives the width that a widget asks for, in pixels.}
        description {The width that the widget needs for its content and its options, such as `-width`.}
        returns {An integer.}
        example {
            frame .rw -width 35
            winfo reqwidth .rw
        } {35}
        error {winfo reqwidth} {wrong # args: should be "winfo reqwidth window"} {TCL WRONGARGS}
        error {winfo reqwidth .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand rgb {
        synopsis {winfo rgb WINDOW COLOR}
        summary {Gives the red, green, and blue values of a color.}
        description {COLOR is a color name, such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. Each value is from 0 to 65535.}
        returns {A list of three integers.}
        example {winfo rgb . red} {65535 0 0}
        example {winfo rgb . #123} {4369 8738 13107}
        error {winfo rgb . nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
        error {winfo rgb . #abz} {invalid color name "#abz"} {TK VALUE COLOR}
    }

    subcommand rootx {
        synopsis {winfo rootx WINDOW}
        summary {Gives the x position of the left edge of a widget on the screen.}
        description {The position includes the position of the toplevel. Call `update` first for the current value.}
        returns {An integer.}
        example {
            frame .f -width 40 -height 30
            pack .f
            frame .f.b -width 20 -height 10
            place .f.b -x 5 -y 6
            update
            expr {[winfo rootx .f.b] - [winfo rootx .]}
        } {5}
        error {winfo rootx} {wrong # args: should be "winfo rootx window"} {TCL WRONGARGS}
        error {winfo rootx .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand rooty {
        synopsis {winfo rooty WINDOW}
        summary {Gives the y position of the top edge of a widget on the screen.}
        description {The position includes the position of the toplevel. Call `update` first for the current value.}
        returns {An integer.}
        example {
            frame .f -width 40 -height 30
            pack .f
            frame .f.b -width 20 -height 10
            place .f.b -x 5 -y 6
            update
            expr {[winfo rooty .f.b] - [winfo rooty .]}
        } {6}
        error {winfo rooty} {wrong # args: should be "winfo rooty window"} {TCL WRONGARGS}
        error {winfo rooty .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand screen {
        synopsis {winfo screen WINDOW}
        summary {Gives the name of the screen of a widget.}
        description {The name has the form of X11, `DISPLAY.SCREEN`, such as `:0.0`.}
        returns {A screen name.}
        example {string match *.* [winfo screen .]} {1}
        error {winfo screen} {wrong # args: should be "winfo screen window"} {TCL WRONGARGS}
        error {winfo screen .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand screencells {
        synopsis {winfo screencells WINDOW}
        summary {Gives the count of cells in the default colormap of the screen.}
        description {ztk has no colormap. The result is 256.}
        returns {An integer.}
        example {winfo screencells .} {256}
        error {winfo screencells} {wrong # args: should be "winfo screencells window"} {TCL WRONGARGS}
        error {winfo screencells .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand screendepth {
        synopsis {winfo screendepth WINDOW}
        summary {Gives the count of bits for each pixel of the screen.}
        description {ztk gives 24.}
        returns {An integer.}
        example {winfo screendepth .} {24}
        error {winfo screendepth} {wrong # args: should be "winfo screendepth window"} {TCL WRONGARGS}
        error {winfo screendepth .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand screenheight {
        synopsis {winfo screenheight WINDOW}
        summary {Gives the height of the screen in pixels.}
        description {The height of the screen of the toplevel of WINDOW.}
        returns {An integer.}
        example {expr {[winfo screenheight .] > 0}} {1}
        error {winfo screenheight} {wrong # args: should be "winfo screenheight window"} {TCL WRONGARGS}
        error {winfo screenheight .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand screenmmheight {
        synopsis {winfo screenmmheight WINDOW}
        summary {Gives the height of the screen in millimeters.}
        description {The value comes from the size in pixels and the pixels for each millimeter of ztk.}
        returns {An integer.}
        example {expr {[winfo screenmmheight .] > 0}} {1}
        error {winfo screenmmheight} {wrong # args: should be "winfo screenmmheight window"} {TCL WRONGARGS}
        error {winfo screenmmheight .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand screenmmwidth {
        synopsis {winfo screenmmwidth WINDOW}
        summary {Gives the width of the screen in millimeters.}
        description {The value comes from the size in pixels and the pixels for each millimeter of ztk.}
        returns {An integer.}
        example {expr {[winfo screenmmwidth .] > 0}} {1}
        error {winfo screenmmwidth} {wrong # args: should be "winfo screenmmwidth window"} {TCL WRONGARGS}
        error {winfo screenmmwidth .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand screenvisual {
        synopsis {winfo screenvisual WINDOW}
        summary {Gives the class of the default visual of the screen.}
        description {ztk gives `truecolor`.}
        returns {A visual class.}
        example {winfo screenvisual .} {truecolor}
        error {winfo screenvisual} {wrong # args: should be "winfo screenvisual window"} {TCL WRONGARGS}
        error {winfo screenvisual .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand screenwidth {
        synopsis {winfo screenwidth WINDOW}
        summary {Gives the width of the screen in pixels.}
        description {The width of the screen of the toplevel of WINDOW.}
        returns {An integer.}
        example {expr {[winfo screenwidth .] > 0}} {1}
        error {winfo screenwidth} {wrong # args: should be "winfo screenwidth window"} {TCL WRONGARGS}
        error {winfo screenwidth .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand server {
        synopsis {winfo server WINDOW}
        summary {Gives a description of the display server.}
        description {ztk gives `ztk`. Tk on X11 gives the version and the vendor of the X server.}
        returns {A string.}
        example {winfo server .} {ztk}
        error {winfo server} {wrong # args: should be "winfo server window"} {TCL WRONGARGS}
        error {winfo server .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand toplevel {
        synopsis {winfo toplevel WINDOW}
        summary {Gives the toplevel that contains a widget.}
        description {For a toplevel, the result is the toplevel itself.}
        returns {A widget name.}
        example {
            toplevel .tt
            frame .tt.in
            list [winfo toplevel .tt.in] [winfo toplevel .tt]
        } {.tt .tt}
        error {winfo toplevel} {wrong # args: should be "winfo toplevel window"} {TCL WRONGARGS}
        error {winfo toplevel .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand viewable {
        synopsis {winfo viewable WINDOW}
        summary {Gives whether a widget and each of its ancestors are mapped.}
        description {1 when the widget can be on the screen: the widget and each ancestor up to its toplevel are mapped. A widget in a withdrawn toplevel gives 0.}
        returns {0 or 1.}
        example {
            frame .v
            pack .v
            update
            winfo viewable .v
        } {1}
        example {
            toplevel .vt
            wm withdraw .vt
            update
            winfo viewable .vt
        } {0}
        error {winfo viewable} {wrong # args: should be "winfo viewable window"} {TCL WRONGARGS}
        error {winfo viewable .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand visual {
        synopsis {winfo visual WINDOW}
        summary {Gives the class of the visual of a widget.}
        description {ztk gives `truecolor`, or `directcolor` for a window in a frame or a toplevel with `-visual directcolor`.}
        returns {A visual class.}
        example {winfo visual .} {truecolor}
        error {winfo visual} {wrong # args: should be "winfo visual window"} {TCL WRONGARGS}
        error {winfo visual .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand visualid {
        synopsis {winfo visualid WINDOW}
        summary {Gives the identifier of the visual of a widget.}
        description {ztk gives `0x21` for the TrueColor visual and `0x22` for the DirectColor visual, as `winfo visualsavailable . includeids` lists them.}
        returns {A hexadecimal string.}
        example {winfo visualid .} {0x21}
        error {winfo visualid} {wrong # args: should be "winfo visualid window"} {TCL WRONGARGS}
        error {winfo visualid .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand visualsavailable {
        synopsis {winfo visualsavailable WINDOW ?includeids?}
        summary {Gives the visuals of the screen of a widget.}
        description {Each element is the class of a visual and its depth. ztk has three visuals: `truecolor` and `directcolor` with the depth 24, and `truecolor` with the depth 32, the visual with alpha of an X server. `truecolor` of 24 bits is the default visual. With `includeids`, each element also has the identifier of the visual, as `winfo visualid` gives it.}
        returns {A list of visuals.}
        example {winfo visualsavailable .} {{truecolor 24} {directcolor 24} {truecolor 32}}
        example {winfo visualsavailable . includeids} {{truecolor 24 0x21} {directcolor 24 0x22} {truecolor 32 0x23}}
        error {winfo visualsavailable . other} {bad argument "other": must be includeids} NONE
        error {winfo visualsavailable} {wrong # args: should be "winfo visualsavailable window ?includeids?"} {TCL WRONGARGS}
    }

    subcommand vrootheight {
        synopsis {winfo vrootheight WINDOW}
        summary {Gives the height of the virtual root window of a widget.}
        description {ztk has no virtual root window, so the result is the height of the screen.}
        returns {An integer.}
        example {expr {[winfo vrootheight .] == [winfo screenheight .]}} {1}
        error {winfo vrootheight} {wrong # args: should be "winfo vrootheight window"} {TCL WRONGARGS}
        error {winfo vrootheight .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand vrootwidth {
        synopsis {winfo vrootwidth WINDOW}
        summary {Gives the width of the virtual root window of a widget.}
        description {ztk has no virtual root window, so the result is the width of the screen.}
        returns {An integer.}
        example {expr {[winfo vrootwidth .] == [winfo screenwidth .]}} {1}
        error {winfo vrootwidth} {wrong # args: should be "winfo vrootwidth window"} {TCL WRONGARGS}
        error {winfo vrootwidth .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand vrootx {
        synopsis {winfo vrootx WINDOW}
        summary {Gives the x offset of the virtual root window of a widget.}
        description {ztk has no virtual root window, so the result is 0.}
        returns {An integer.}
        example {winfo vrootx .} {0}
        error {winfo vrootx} {wrong # args: should be "winfo vrootx window"} {TCL WRONGARGS}
        error {winfo vrootx .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand vrooty {
        synopsis {winfo vrooty WINDOW}
        summary {Gives the y offset of the virtual root window of a widget.}
        description {ztk has no virtual root window, so the result is 0.}
        returns {An integer.}
        example {winfo vrooty .} {0}
        error {winfo vrooty} {wrong # args: should be "winfo vrooty window"} {TCL WRONGARGS}
        error {winfo vrooty .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand width {
        synopsis {winfo width WINDOW}
        summary {Gives the width of a widget in pixels.}
        description {The width that the geometry manager gave the widget at the last layout. A widget that has had no layout gives 1. Call `update` first for the current value.}
        returns {An integer.}
        example {
            frame .w -width 30 -height 10
            pack .w
            update
            winfo width .w
        } {30}
        error {winfo width} {wrong # args: should be "winfo width window"} {TCL WRONGARGS}
        error {winfo width .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand x {
        synopsis {winfo x WINDOW}
        summary {Gives the x position of the left edge of a widget in its parent.}
        description {The position is relative to the inner top left corner of the parent. For a toplevel, it is the position on the screen.}
        returns {An integer.}
        example {
            frame .f -width 40 -height 30
            pack .f
            frame .f.b -width 20 -height 10
            place .f.b -x 5 -y 6
            update
            winfo x .f.b
        } {5}
        error {winfo x} {wrong # args: should be "winfo x window"} {TCL WRONGARGS}
        error {winfo x .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand y {
        synopsis {winfo y WINDOW}
        summary {Gives the y position of the top edge of a widget in its parent.}
        description {The position is relative to the inner top left corner of the parent. For a toplevel, it is the position on the screen.}
        returns {An integer.}
        example {
            frame .f -width 40 -height 30
            pack .f
            frame .f.b -width 20 -height 10
            place .f.b -x 5 -y 6
            update
            winfo y .f.b
        } {6}
        error {winfo y} {wrong # args: should be "winfo y window"} {TCL WRONGARGS}
        error {winfo y .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }
}
