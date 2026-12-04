# The reference of the command wm. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command wm {
    area widgets
    kind command
    since 1.0.0-beta.1
    synopsis {wm SUBCOMMAND WINDOW ?ARG ...?}
    summary {Gives or sets the properties of a toplevel window: the title, the size, the state, and the hints for the window manager.}
    description {
        Each subcommand works on WINDOW, which is `.` or a widget of `toplevel`. Another widget gives the error `window "WINDOW" isn't a top-level window`. A subcommand name can be a unique short form, such as `ti` for `title`.

        A subcommand with an optional value sets the value when the call gives it, and gives the current value when the call does not. Some subcommands are hints of X11 for the window manager, such as `wm client` or `wm iconposition`: ztk checks their values as Tk does, keeps them, and gives them back, with no effect on the window. Each subcommand below says which kind it is.

        A close request of the platform, such as a click on the close button, runs the script of `wm protocol WINDOW WM_DELETE_WINDOW`, or destroys the window when it has no script.
    }
    see {{wm title} {wm geometry} {wm protocol} {wm state} winfo destroy}
    difference {`wm manage` and `wm forget` have no effect. In Tk 8.6.16 they make a frame a toplevel, and a toplevel a frame.}
    difference {A new toplevel is on the screen when `toplevel` returns. Tk 8.6.16 maps it at the next idle time, so before `update` it is not in `wm stackorder` and is not mapped.}
    difference {A position from the right or the bottom, such as `-0-0`, is given back as `+0+0`. Tk 8.6.16 keeps `-0-0`.}
    difference {`wm attributes` has the attributes of X11 on each platform, and `-orientation` and `-zoom` of ztk. Tk 8.6.16 has other attributes on Windows and macOS, such as `-transparentcolor` and `-modified`.}
    difference {`wm state WINDOW zoomed` is accepted on each platform. On X11, Tk 8.6.16 gives an error for `zoomed`.}
    difference {In Tk 8.6.16 on X11, `-zoom` is a short form of `-zoomed`. In ztk it is its own attribute.}
    example {
        toplevel .dlg
        wm title .dlg Settings
        wm geometry .dlg 300x200
        update
        list [wm title .dlg] [winfo width .dlg] [winfo height .dlg]
    } {Settings 300 200}
    error {wm} {wrong # args: should be "wm option window ?arg ...?"} {TCL WRONGARGS}
    error {wm bogus .} {bad option "bogus": must be aspect, attributes, client, colormapwindows, command, deiconify, focusmodel, forget, frame, geometry, grid, group, iconbitmap, iconify, iconmask, iconname, iconphoto, iconposition, iconwindow, manage, maxsize, minsize, overrideredirect, positionfrom, protocol, resizable, sizefrom, stackorder, state, title, transient, or withdraw} {TCL LOOKUP INDEX option bogus}
    error {
        frame .f
        wm title .f
    } {window ".f" isn't a top-level window} {TK LOOKUP TOPLEVEL .f}
    error {wm title .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}

    subcommand aspect {
        synopsis {wm aspect WINDOW ?MINNUMER MINDENOM MAXNUMER MAXDENOM?}
        summary {Gives or sets the limits of the ratio of width to height of a toplevel.}
        description {In Tk, the window manager keeps the ratio of the width to the height between MINNUMER/MINDENOM and MAXNUMER/MAXDENOM. Each value must be an integer above 0, and an empty MINNUMER removes the limits. ztk keeps the values with no effect on the window.}
        returns {A list of four values, or an empty string.}
        example {
            toplevel .t
            wm aspect .t 1 2 3 4
            wm aspect .t
        } {1 2 3 4}
        error {wm aspect .t 0 1 1 1} {aspect number can't be <= 0} {TK VALUE ASPECT}
        error {wm aspect .t x 1 1 1} {expected integer but got "x"} {TCL VALUE INTEGER}
    }

    subcommand attributes {
        synopsis {wm attributes WINDOW}
        synopsis {wm attributes WINDOW OPTION}
        synopsis {wm attributes WINDOW OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the attributes of a toplevel that depend on the platform.}
        description {With no OPTION, gives each attribute and its value. With one OPTION, gives its value. With pairs, sets them. The attributes are the attributes of Tk on X11 and two of ztk, `-orientation` and `-zoom`.}
        returns {A list of attributes and values, one value, or an empty string.}
        example {
            toplevel .t
            wm attributes .t
        } {-alpha 1.0 -topmost 0 -zoomed 0 -fullscreen 0 -type {} -orientation any -zoom 1.0}
        error {wm attributes .t -bogus} {bad attribute "-bogus": must be -alpha, -topmost, -zoomed, -fullscreen, -type, -orientation, or -zoom} {TCL LOOKUP INDEX attribute -bogus}
        error {wm attributes .t -alpha 0.5 -topmost} {wrong # args: should be "wm attributes window ?-attribute ?value ...??"} {TCL WRONGARGS}

        option -alpha {
            value FRACTION
            type number
            default 1.0
            summary {The opacity of the window, from 0.0 to 1.0.}
            description {A value below 0.0 is 0.0, and a value above 1.0 is 1.0. ztk keeps the value with no effect on the window.}
            error {wm attributes .t -alpha x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
            example {
                toplevel .a
                wm attributes .a -alpha 0.5
                wm attributes .a -alpha
            } 0.5
        }
        option -fullscreen {
            value BOOLEAN
            type boolean
            default 0
            summary {Shows the window on the whole screen with no title bar.}
            description {A backend with a full screen state gives the window the whole screen. The headless backend stores the value.}
            example {
                toplevel .fs
                wm attributes .fs -fullscreen 1
                wm attributes .fs -fullscreen
            } 1
            error {toplevel .fs2
                wm attributes .fs2 -fullscreen x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
        }
        option -orientation {
            value ORIENTATION
            type orientation
            default any
            summary {The orientation of the screen that the app asks for on a phone.}
            description {`portrait` and `landscape` ask the platform to keep the screen in that orientation, and `any` lets the screen turn. A desktop backend stores the value.}
            values {any landscape portrait}
            example {
                toplevel .or
                wm attributes .or -orientation portrait
                wm attributes .or -orientation
            } portrait
            error {toplevel .or2
                wm attributes .or2 -orientation up} {bad orientation "up": must be any, landscape, or portrait} NONE
        }
        option -topmost {
            value BOOLEAN
            type boolean
            default 0
            summary {Keeps the window above the other windows.}
            description {A backend that can keep a window on top does so while the value is 1.}
            example {
                toplevel .tm
                wm attributes .tm -topmost 1
                wm attributes .tm -topmost
            } 1
            error {toplevel .tm2
                wm attributes .tm2 -topmost x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
        }
        option -type {
            value TYPES
            type list
            default {}
            summary {A list of window types of X11 for the window manager, such as `dialog`.}
            description {ztk stores the list.}
            noerrors {ztk stores each value with no check.}
            example {
                toplevel .ty
                wm attributes .ty -type {dialog utility}
                wm attributes .ty -type
            } {dialog utility}
        }
        option -zoom {
            value FACTOR
            type number
            default 1.0
            summary {The scale of the content of the window, from 0.25 to 8.}
            description {A factor of ztk for the size of the widgets of the window, such as 2 for twice the size.}
            example {
                toplevel .zm
                wm attributes .zm -zoom 2
                wm attributes .zm -zoom
            } 2
            error {toplevel .zm2
                wm attributes .zm2 -zoom 9} {bad zoom "9": must be from 0.25 to 8} NONE
            error {toplevel .zm3
                wm attributes .zm3 -zoom x} {expected floating-point number but got "x"} NONE
        }
        option -zoomed {
            value BOOLEAN
            type boolean
            default 0
            summary {Maximizes the window.}
            description {A backend with the zoomed state maximizes the window while the value is 1. }
            error {wm attributes .t -zoomed x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
            example {
                toplevel .zd
                wm attributes .zd -zoomed 1
                wm attributes .zd -zoomed
            } 1
        }
    }

    subcommand client {
        synopsis {wm client WINDOW ?NAME?}
        summary {Gives or sets the name of the host of the application, for the window manager.}
        description {A property of X11 for session managers. With NAME, sets the value. With no NAME, gives it. ztk stores the value with no check and with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm client .t host1
            wm client .t
        } {host1}
        error {wm client .t a b} {wrong # args: should be "wm client window ?name?"} {TCL WRONGARGS}
    }

    subcommand colormapwindows {
        synopsis {wm colormapwindows WINDOW ?WINDOWLIST?}
        summary {Gives or sets the widgets with their own colormap, for the window manager.}
        description {A property of X11. Each element must be a widget. ztk has no colormap, and keeps the list with no effect.}
        returns {A list of widget names, or an empty string.}
        example {
            toplevel .t
            wm colormapwindows .t .t
            wm colormapwindows .t
        } {.t}
        error {wm colormapwindows .t a b} {wrong # args: should be "wm colormapwindows window ?windowList?"} {TCL WRONGARGS}
        error {wm colormapwindows .t .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand command {
        synopsis {wm command WINDOW ?COMMAND?}
        summary {Gives or sets the command that starts the application, for a session manager.}
        description {A property of X11 for session managers. With COMMAND, sets the value. With no COMMAND, gives it. COMMAND must be a valid list. ztk keeps the value with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm command .t {prog -x}
            wm command .t
        } {prog -x}
        error {wm command .t a b} {wrong # args: should be "wm command window ?value?"} {TCL WRONGARGS}
        error {wm command .t "a \{"} {unmatched open brace in list} {TCL VALUE LIST BRACE}
    }

    subcommand deiconify {
        synopsis {wm deiconify WINDOW}
        summary {Shows a withdrawn or iconified toplevel in its normal state.}
        description {`wm state` gives `normal` after the call.}
        returns {An empty string.}
        example {
            toplevel .t
            wm withdraw .t
            wm deiconify .t
            update
            list [wm state .t] [winfo ismapped .t]
        } {normal 1}
        error {wm deiconify .t x} {wrong # args: should be "wm deiconify window"} {TCL WRONGARGS}
    }

    subcommand focusmodel {
        synopsis {wm focusmodel WINDOW ?MODEL?}
        summary {Gives or sets the focus model of a toplevel: active or passive.}
        description {`passive`, the default, lets the window manager give the focus to the window. `active` is a window that sets its focus itself. ztk stores the value.}
        returns {The model, or an empty string.}
        example {
            toplevel .t
            set a [wm focusmodel .t]
            wm focusmodel .t active
            list $a [wm focusmodel .t]
        } {passive active}
        error {wm focusmodel .t bad} {bad argument "bad": must be active or passive} {TCL LOOKUP INDEX argument bad}
    }

    subcommand forget {
        synopsis {wm forget WINDOW}
        summary {Makes a toplevel a normal widget, in Tk.}
        description {ztk accepts the call and gives an empty string, with no effect: the window stays a toplevel.}
        returns {An empty string.}
        example {
            toplevel .t
            wm forget .t
            winfo toplevel .t
        } {.t}
        error {
            frame .f
            wm forget .f
        } {window ".f" isn't a top-level window} {TK LOOKUP TOPLEVEL .f}
    }

    subcommand frame {
        synopsis {wm frame WINDOW}
        summary {Gives the identifier of the outer frame of a toplevel.}
        description {ztk has no separate frame window. The result is a hexadecimal number for the window.}
        returns {A hexadecimal string.}
        example {
            toplevel .t
            string match 0x* [wm frame .t]
        } {1}
        error {wm frame .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand geometry {
        synopsis {wm geometry WINDOW ?GEOMETRY?}
        summary {Gives or sets the size and the position of a toplevel.}
        description {GEOMETRY has the form `WIDTHxHEIGHT+X+Y`, `WIDTHxHEIGHT`, or `+X+Y`, with an optional `=` at the start. A size from the script stops the automatic size of the window from its layout. A position alone moves the window and keeps its size. With no GEOMETRY, gives the current size and position.}
        returns {A geometry string, or an empty string.}
        example {
            toplevel .t
            wm geometry .t 200x100+10+20
            update
            list [wm geometry .t] [winfo width .t] [winfo height .t]
        } {200x100+10+20 200 100}
        example {
            wm geometry .t =120x60
            update
            wm geometry .t +30+40
            update
            wm geometry .t
        } {120x60+30+40}
        error {wm geometry .t bad} {bad geometry specifier "bad"} {TK VALUE GEOMETRY}
        error {wm geometry .t 100x50+10} {bad geometry specifier "100x50+10"} {TK VALUE GEOMETRY}
    }

    subcommand grid {
        synopsis {wm grid WINDOW ?BASEWIDTH BASEHEIGHT WIDTHINC HEIGHTINC?}
        summary {Gives or sets the grid of a toplevel, so that its size goes in steps of a cell.}
        description {With a grid, `wm geometry` gives and sets the size in cells: BASEWIDTH and BASEHEIGHT cells for the requested size, and one step of WIDTHINC or HEIGHTINC pixels for each cell more. A text or a listbox with `-setgrid 1` sets the grid. Four empty values remove the grid. ztk stores the values with no check.}
        returns {A list of four values, or an empty string.}
        example {
            toplevel .t
            wm grid .t 1 1 10 10
            wm grid .t
        } {1 1 10 10}
        example {
            wm grid .t 1 1 10 10
            wm grid .t {} {} {} {}
            wm grid .t
        } {}
        error {wm grid .t -1 1 1 1} {baseWidth can't be < 0} {TK VALUE GRID}
        error {wm grid .t 1 1 0 1} {widthInc can't be <= 0} {TK VALUE GRID}
    }

    subcommand group {
        synopsis {wm group WINDOW ?LEADER?}
        summary {Gives or sets the leader of the group of a toplevel.}
        description {A property of X11: the window manager can iconify the windows of a group together. The name must be a widget.}
        returns {A widget name, or an empty string.}
        example {
            toplevel .t
            wm group .t .
            wm group .t
        } {.}
        error {wm group .t a b} {wrong # args: should be "wm group window ?pathName?"} {TCL WRONGARGS}
        error {wm group .t .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand iconbitmap {
        synopsis {wm iconbitmap WINDOW ?BITMAP?}
        summary {Gives or sets a bitmap for the icon of a toplevel.}
        description {A bitmap name of Tk, such as `info`, or `@FILE`. With BITMAP, sets the value. With no BITMAP, gives it. ztk checks the bitmap and keeps the value with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm iconbitmap .t info
            wm iconbitmap .t
        } {info}
        error {wm iconbitmap .t nosuch} {bitmap "nosuch" not defined} {TK LOOKUP BITMAP nosuch}
    }

    subcommand iconify {
        synopsis {wm iconify WINDOW}
        summary {Makes a toplevel an icon.}
        description {A backend with icons, such as X11, minimizes the window. The headless backend and the direct backend have no icons: the window stays, and `wm state` gives `iconic`.}
        returns {An empty string.}
        example {
            toplevel .t
            wm iconify .t
            wm state .t
        } {iconic}
        error {wm iconify .t x} {wrong # args: should be "wm iconify window"} {TCL WRONGARGS}
    }

    subcommand iconmask {
        synopsis {wm iconmask WINDOW ?BITMAP?}
        summary {Gives or sets a bitmap for the shape of the icon of a toplevel.}
        description {A bitmap name of Tk, such as `info`. With BITMAP, sets the value. With no BITMAP, gives it. ztk checks the bitmap and keeps the value with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm iconmask .t info
            wm iconmask .t
        } {info}
        error {wm iconmask .t a b} {wrong # args: should be "wm iconmask window ?bitmap?"} {TCL WRONGARGS}
        error {wm iconmask .t nosuch} {bitmap "nosuch" not defined} {TK LOOKUP BITMAP nosuch}
    }

    subcommand iconname {
        synopsis {wm iconname WINDOW ?NAME?}
        summary {Gives or sets the name under the icon of a toplevel.}
        description {The text that the platform shows with the icon of the window. With NAME, sets the value. With no NAME, gives it. ztk stores the value with no check and with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm iconname .t Notes
            wm iconname .t
        } {Notes}
        error {wm iconname .t a b} {wrong # args: should be "wm iconname window ?newName?"} {TCL WRONGARGS}
    }

    subcommand iconphoto {
        synopsis {wm iconphoto WINDOW ?-default? IMAGE ?IMAGE ...?}
        summary {Sets the icon of a toplevel from photo images.}
        description {Each IMAGE is a photo of `image create photo`, such as the icon at several sizes. The pixels go to the backend at the call, so a later change of a photo does not change the icon. `-default` also gives the photos to the backend as the default icon of the application.}
        returns {An empty string, or a list of images.}
        example {
            toplevel .t
            image create photo ic -width 16 -height 16
            wm iconphoto .t ic
        } {}
        error {wm iconphoto .t noimage} {can't use "noimage" as iconphoto: not a photo image} {TK WM ICONPHOTO PHOTO}
    }

    subcommand iconposition {
        synopsis {wm iconposition WINDOW ?X Y?}
        summary {Gives or sets the place of the icon of a toplevel on the screen.}
        description {A hint for the window manager. Each value must be an integer, and an empty X removes the hint. ztk keeps the values with no effect.}
        returns {A list of two values, or an empty string.}
        example {
            toplevel .t
            wm iconposition .t 5 6
            wm iconposition .t
        } {5 6}
        error {wm iconposition .t x 1} {expected integer but got "x"} {TCL VALUE INTEGER}
    }

    subcommand iconwindow {
        synopsis {wm iconwindow WINDOW ?WINDOW2?}
        summary {Gives or sets a widget to show as the icon of a toplevel.}
        description {In Tk, the window manager shows WINDOW2 in place of the icon. With WINDOW2, sets the value. With no WINDOW2, gives it. WINDOW2 must be a toplevel, and it is withdrawn. ztk keeps the value with no effect on the icon.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm iconwindow .t .
            wm iconwindow .t
        } {.}
        error {wm iconwindow .t a b} {wrong # args: should be "wm iconwindow window ?pathName?"} {TCL WRONGARGS}
        error {wm iconwindow .t .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand manage {
        synopsis {wm manage WINDOW}
        summary {Makes a widget a toplevel, in Tk.}
        description {ztk accepts the call on a toplevel and gives an empty string, with no effect. Another widget gives an error.}
        returns {An empty string.}
        example {
            toplevel .t
            wm manage .t
        } {}
        error {
            frame .f
            wm manage .f
        } {window ".f" isn't a top-level window} {TK LOOKUP TOPLEVEL .f}
    }

    subcommand maxsize {
        synopsis {wm maxsize WINDOW ?WIDTH HEIGHT?}
        summary {Gives or sets the largest size of a toplevel.}
        description {The user cannot make the window larger than WIDTH and HEIGHT pixels. With no size, gives the current maximum. The default is the size of the screen less 15 and 30 pixels, as in Tk on X11. A size of 0 or less goes back to the default.}
        returns {A list of two integers, or an empty string.}
        example {
            toplevel .t
            wm maxsize .t 300 200
            wm maxsize .t
        } {300 200}
        error {wm maxsize .t 1} {wrong # args: should be "wm maxsize window ?width height?"} {TCL WRONGARGS}
        error {wm maxsize .t x 1} {expected integer but got "x"} {TCL VALUE INTEGER}
    }

    subcommand minsize {
        synopsis {wm minsize WINDOW ?WIDTH HEIGHT?}
        summary {Gives or sets the smallest size of a toplevel.}
        description {The user cannot make the window smaller than WIDTH and HEIGHT pixels. With no size, gives the current minimum. The default is 1 1.}
        returns {A list of two integers, or an empty string.}
        example {
            toplevel .t
            wm minsize .t 50 40
            wm minsize .t
        } {50 40}
        error {wm minsize .t 1} {wrong # args: should be "wm minsize window ?width height?"} {TCL WRONGARGS}
        error {wm minsize .t x 1} {expected integer but got "x"} {TCL VALUE INTEGER}
    }

    subcommand overrideredirect {
        synopsis {wm overrideredirect WINDOW ?BOOLEAN?}
        summary {Gives or sets whether a toplevel has no title bar and no frame of the window manager.}
        description {A window with the value 1, such as a menu or a tooltip, has no frame and no title bar that ztk draws. With no BOOLEAN, gives the current value.}
        returns {0 or 1, or an empty string.}
        example {
            toplevel .t
            wm overrideredirect .t 1
            wm overrideredirect .t
        } {1}
        error {wm overrideredirect .t x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
    }

    subcommand positionfrom {
        synopsis {wm positionfrom WINDOW ?WHO?}
        summary {Gives or sets who asked for the position of a toplevel: program or user.}
        description {A hint for the window manager: `program` or `user`. With WHO, sets the value, and an empty WHO removes it. With no WHO, gives it. ztk keeps the value with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm positionfrom .t user
            wm positionfrom .t
        } {user}
        error {wm positionfrom .t x} {bad argument "x": must be program or user} {TCL LOOKUP INDEX argument x}
    }

    subcommand protocol {
        synopsis {wm protocol WINDOW ?NAME? ?SCRIPT?}
        summary {Gives or sets the script for a request of the window manager, such as a click on the close button.}
        description {A protocol is a name of X11, such as `WM_DELETE_WINDOW`, the request to close the window. With a script for it, a close request runs the script. With no script, a close request destroys the window. ztk keeps the script of any other name, and the platform sends only `WM_DELETE_WINDOW`. With NAME and SCRIPT, sets the script, and an empty SCRIPT removes it. With NAME, gives its script. With no NAME, gives the names of the protocols that have a script.}
        returns {A script, a list of names, or an empty string.}
        example {
            toplevel .t
            wm protocol .t WM_DELETE_WINDOW {set ::closing 1}
            list [wm protocol .t] [wm protocol .t WM_DELETE_WINDOW]
        } {WM_DELETE_WINDOW {set ::closing 1}}
        example {
            wm protocol .t WM_DELETE_WINDOW {}
            wm protocol .t
        } {}
        error {wm protocol .t a b c} {wrong # args: should be "wm protocol window ?name? ?command?"} {TCL WRONGARGS}
    }

    subcommand resizable {
        synopsis {wm resizable WINDOW ?WIDTH HEIGHT?}
        summary {Gives or sets whether the user can change the width and the height of a toplevel.}
        description {WIDTH and HEIGHT are booleans. A window that is not resizable in either direction has no maximize button in a title bar that ztk draws. With no values, gives the current pair.}
        returns {A list of two booleans, or an empty string.}
        example {
            toplevel .t
            set a [wm resizable .t]
            wm resizable .t 0 1
            list $a [wm resizable .t]
        } {{1 1} {0 1}}
        error {wm resizable .t x 1} {expected boolean value but got "x"} {TCL VALUE NUMBER}
        error {wm resizable .t 1} {wrong # args: should be "wm resizable window ?width height?"} {TCL WRONGARGS}
    }

    subcommand sizefrom {
        synopsis {wm sizefrom WINDOW ?WHO?}
        summary {Gives or sets who asked for the size of a toplevel: program or user.}
        description {A hint for the window manager: `program` or `user`. With WHO, sets the value, and an empty WHO removes it. With no WHO, gives it. ztk keeps the value with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm sizefrom .t program
            wm sizefrom .t
        } {program}
        error {wm sizefrom .t x} {bad argument "x": must be program or user} {TCL LOOKUP INDEX argument x}
    }

    subcommand stackorder {
        synopsis {wm stackorder WINDOW}
        summary {Gives the toplevels in the stacking order, from the bottom to the top.}
        description {With only WINDOW, gives WINDOW and each toplevel inside it that is on the screen, from the bottom to the top. With `isabove` or `isbelow`, gives 1 when WINDOW is above or below the second toplevel, else 0. Both windows must be on the screen.}
        returns {A list of widget names.}
        example {
            toplevel .t
            update
            wm stackorder .t
        } {.t}
        error {
            toplevel .so2
            wm withdraw .so2
            wm stackorder .so2 isabove .
        } {window ".so2" isn't mapped} {TK WM STACK MAPPED}
    }

    subcommand state {
        synopsis {wm state WINDOW ?STATE?}
        summary {Gives or sets the state of a toplevel: normal, iconic, withdrawn, or zoomed.}
        description {`normal` shows the window, `iconic` makes it an icon, `withdrawn` removes it from the screen, and `zoomed` maximizes it on a backend that has the zoomed state. `icon` is the same as `iconic`. With no STATE, gives the current state.}
        returns {The state, or an empty string.}
        example {
            toplevel .t
            wm state .t withdrawn
            set a [wm state .t]
            wm state .t normal
            list $a [wm state .t]
        } {withdrawn normal}
        error {wm state .t bad} {bad argument "bad": must be normal, iconic, withdrawn, or zoomed} {TCL LOOKUP INDEX argument bad}
    }

    subcommand title {
        synopsis {wm title WINDOW ?TITLE?}
        summary {Gives or sets the title of a toplevel.}
        description {The title shows in the title bar of the window and in the list of windows of the platform. The default title of `.` is the name of the application, and the default title of another toplevel is its name.}
        returns {The title, or an empty string.}
        example {
            toplevel .t
            wm title .t Notes
            wm title .t
        } {Notes}
        example {
            toplevel .t2
            wm title .t2
        } {t2}
        error {wm title .t a b} {wrong # args: should be "wm title window ?newTitle?"} {TCL WRONGARGS}
    }

    subcommand transient {
        synopsis {wm transient WINDOW ?CONTAINER?}
        summary {Gives or sets the window that a dialog belongs to.}
        description {A transient window, such as a dialog, stays above CONTAINER on most platforms. An empty CONTAINER makes the window a normal window again. With no CONTAINER, gives the current one, or an empty string.}
        returns {A widget name, or an empty string.}
        example {
            toplevel .t
            wm transient .t .
            wm transient .t
        } {.}
        example {
            wm transient .t .
            wm transient .t {}
            wm transient .t
        } {}
        error {wm transient .t .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand withdraw {
        synopsis {wm withdraw WINDOW}
        summary {Removes a toplevel from the screen.}
        description {The window and its widgets stay, and `wm deiconify` shows the window again. `wm state` gives `withdrawn`.}
        returns {An empty string.}
        example {
            toplevel .t
            update
            wm withdraw .t
            update
            list [wm state .t] [winfo ismapped .t]
        } {withdrawn 0}
        error {wm withdraw .t x} {wrong # args: should be "wm withdraw window"} {TCL WRONGARGS}
    }
}
