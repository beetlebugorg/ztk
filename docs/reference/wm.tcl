# The reference of the command wm. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command wm {
    area windows
    kind command
    since 1.0.0-beta.1
    synopsis {wm SUBCOMMAND WINDOW ?ARG ...?}
    summary {Gives or sets the properties of a toplevel window: the title, the size, the state, and the hints for the window manager.}
    description {
        Each subcommand works on WINDOW: `.`, a widget of `toplevel`, a frame or labelframe of `wm manage`, or a `menu`, as in Tk. Another widget gives the error `window "WINDOW" isn't a top-level window`. A subcommand name can be a unique short form, such as `ti` for `title`.

        A subcommand with an optional value sets the value when the call gives it, and gives the current value when the call does not. Some subcommands are hints of X11 for the window manager, such as `wm client` or `wm iconposition`: ztk stores their values and gives them back, with no effect on the window. Each subcommand below says which kind it is.

        A close request of the platform, such as a click on the close button, runs the script of `wm protocol WINDOW WM_DELETE_WINDOW`, or destroys the window when it has no script.
    }
    see {{wm title} {wm geometry} {wm protocol} {wm state} winfo destroy}
    difference {Some errors of `wm` still have the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TCL WRONGARGS` or `TK LOOKUP TOPLEVEL`.}
    difference {A position from the right or the bottom, such as `-0-0`, is given back as the place of the frame from the top left, such as `+1340+916`. Tk 8.6.16 keeps `-0-0`.}
    difference {`wm attributes` has the attributes of Tk on Windows for the windowing system `win32`, and the attributes of Tk on X11 for the others, also on macOS. Tk 8.6.16 on macOS has other attributes, such as `-modified`. The attributes of ztk, `-orientation` and `-zoom`, and `-zoomed` on Windows, are not in the list of all attributes.}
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
    error {wm bogus .} {bad option "bogus": must be aspect, attributes, client, colormapwindows, command, deiconify, focusmodel, forget, frame, geometry, grid, group, iconbitmap, iconify, iconmask, iconname, iconphoto, iconposition, iconwindow, manage, maxsize, minsize, overrideredirect, positionfrom, protocol, resizable, sizefrom, stackorder, state, title, transient, or withdraw} {TCL LOOKUP INDEX option bogus} -tcl 8.6
    error {wm bogus .} {bad option "bogus": must be aspect, attributes, client, colormapwindows, command, deiconify, focusmodel, forget, frame, geometry, grid, group, iconbadge, iconbitmap, iconify, iconmask, iconname, iconphoto, iconposition, iconwindow, manage, maxsize, minsize, overrideredirect, positionfrom, protocol, resizable, sizefrom, stackorder, state, title, transient, or withdraw} {TCL LOOKUP INDEX option bogus} -tcl 9.1
    error {
        frame .f
        wm title .f
    } {window ".f" isn't a top-level window} NONE
    error {wm title .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}

    subcommand aspect {
        synopsis {wm aspect WINDOW ?MINNUMER MINDENOM MAXNUMER MAXDENOM?}
        summary {Gives or sets the limits of the ratio of width to height of a toplevel.}
        description {In Tk, the window manager keeps the ratio of the width to the height between MINNUMER/MINDENOM and MAXNUMER/MAXDENOM. ztk stores the four values with no effect on the window.}
        returns {A list of four values, or an empty string.}
        example {
            toplevel .t
            wm aspect .t 1 2 3 4
            wm aspect .t
        } {1 2 3 4}
        error {wm aspect .t 1 2 3} {wrong # args: should be "wm aspect window ?minNumer minDenom maxNumer maxDenom?"} {TCL WRONGARGS}
        error {wm aspect .t 1 0 3 4} {aspect number can't be <= 0} NONE
    }

    subcommand attributes {
        synopsis {wm attributes WINDOW}
        synopsis {wm attributes WINDOW OPTION}
        synopsis {wm attributes WINDOW OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the attributes of a toplevel that depend on the platform.}
        description {With no OPTION, gives each attribute of Tk for the windowing system and its value: the attributes of Windows for `win32`, and those of X11 for the others. With one OPTION, gives its value. With pairs, sets them. An OPTION can be a unique short form. The attributes of ztk, `-orientation` and `-zoom`, are not in the list of all attributes. On Windows, `-transparentcolor` is a color or an empty string, and `-disabled` and `-toolwindow` are booleans that ztk stores.}
        returns {A list of attributes and values, one value, or an empty string.}
        example {
            toplevel .t
            wm attributes .t
        } {-alpha 1.0 -topmost 0 -zoomed 0 -fullscreen 0 -type {}} -tcl 8.6
        example {
            toplevel .t
            wm attributes .t
        } {-alpha 1.0 -fullscreen 0 -topmost 0 -type {} -zoomed 0} -tcl 9.1 -note {Tk 9.1 on X11 sorts the attributes.}
        error {wm attributes .t -bogus} {bad attribute "-bogus": must be -alpha, -topmost, -zoomed, -fullscreen, or -type} NONE -tcl 8.6
        error {wm attributes .t -bogus} {bad attribute "-bogus": must be -alpha, -fullscreen, -topmost, -type, or -zoomed} NONE -tcl 9.1
        error {wm attributes .t -alpha 0.5 -topmost} {wrong # args: should be "wm attributes window ?-option value ...?"} {TCL WRONGARGS}

        option -alpha {
            value FRACTION
            type number
            default 1.0
            summary {The opacity of the window, from 0.0 to 1.0.}
            description {A value under 0.0 is 0.0, and a value over 1.0 is 1.0, as in Tk. ztk stores the value with no effect on the window.}
            example {
                toplevel .a
                wm attributes .a -alpha 0.5
                wm attributes .a -alpha
            } 0.5
            example {
                toplevel .a2
                wm attributes .a2 -alpha 7
                wm attributes .a2 -alpha
            } 1.0
            error {toplevel .a3
                wm attributes .a3 -alpha x} {expected floating-point number but got "x"} NONE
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
            description {A backend with the zoomed state maximizes the window while the value is 1. ztk stores the value with no check.}
            noerrors {ztk stores each value with no check.}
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
        description {A property of X11 for session managers. With NAME, sets the value. With no NAME, gives it. ztk stores the value with no effect on the window.}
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
        description {A property of X11. ztk has no colormap, and stores the list. Until a script sets the list, it gives each widget of the toplevel with a `-colormap`, in the order of their creation, then the toplevel. A widget that is destroyed leaves the list.}
        returns {A list of widget names, or an empty string.}
        example {
            toplevel .t
            wm colormapwindows .t .t
            wm colormapwindows .t
        } {.t}
        error {wm colormapwindows .t a b} {wrong # args: should be "wm colormapwindows window ?windowList?"} {TCL WRONGARGS}
    }

    subcommand command {
        synopsis {wm command WINDOW ?COMMAND?}
        summary {Gives or sets the command that starts the application, for a session manager.}
        description {A property of X11 for session managers. With COMMAND, sets the value. With no COMMAND, gives it. ztk stores the value with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm command .t {prog -x}
            wm command .t
        } {prog -x}
        error {wm command .t a b} {wrong # args: should be "wm command window ?value?"} {TCL WRONGARGS}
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
        error {wm focusmodel .t bad} {bad argument "bad": must be active or passive} NONE
    }

    subcommand forget {
        synopsis {wm forget WINDOW}
        summary {Makes a toplevel a frame of its parent again.}
        description {
            The window of WINDOW closes, and WINDOW is a frame of its parent, unmapped until `pack`, `grid`, or `place` places it. Its children, its bindings, and its options stay, also `-menu`, whose menu bar comes back at the next `wm manage`. WINDOW and each mapped widget in it get `<Unmap>`. Then `wm title` and the other subcommands give the error `window "WINDOW" isn't a top-level window`.

            This works for a frame of `wm manage` and for a widget of `toplevel`, which keeps its class `Toplevel`. A widget that is not a toplevel, and `.`, are left as they are, with no error.
        }
        returns {An empty string.}
        example {
            toplevel .t
            label .t.l -text Hello
            pack .t.l
            wm forget .t
            pack .t
            update
            list [winfo toplevel .t.l] [winfo manager .t] [winfo ismapped .t.l]
        } {. pack 1}
        error {wm forget .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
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
        error {wm geometry .t bad} {bad geometry specifier "bad"} NONE
        error {wm geometry .t 100x50+10} {bad geometry specifier "100x50+10"} NONE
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
        error {wm grid .t 1 2 0 4} {widthInc can't be <= 0} NONE
        error {wm grid .t -1 2 3 4} {baseWidth can't be < 0} NONE
    }

    subcommand group {
        synopsis {wm group WINDOW ?LEADER?}
        summary {Gives or sets the leader of the group of a toplevel.}
        description {A property of X11: the window manager can iconify the windows of a group together. ztk stores the name.}
        returns {A widget name, or an empty string.}
        example {
            toplevel .t
            wm group .t .
            wm group .t
        } {.}
        error {wm group .t a b} {wrong # args: should be "wm group window ?pathName?"} {TCL WRONGARGS}
    }

    subcommand iconbadge {
        tcl 9.1
        synopsis {wm iconbadge WINDOW BADGE}
        summary {Shows a badge on the icon of the app, as Tk 9 does.}
        description {With Tcl 9, as in Tk 9. BADGE is a count of 1 or more, `!` for a request for attention, or an empty string to remove the badge. The count goes to the taskbar button or the Dock icon, as `ztk::taskbar badge` does, and `!` asks for attention as `ztk::taskbar attention` does. With `--windowingsystem x11`, as in Tk 9 on X11, the script first sets `::tk::icons::base_icon(WINDOW)` to a photo image.}
        returns {An empty string.}
        difference {`!` asks for attention and draws no badge. Tk 9.1 draws an exclamation point. Tk 8.6.16 has no `wm iconbadge`.}
        example {
            image create photo book -width 16 -height 16
            set ::tk::icons::base_icon(.) book
            wm iconbadge . 3
        } {}
        error {
            image create photo book -width 16 -height 16
            set ::tk::icons::base_icon(.) book
            wm iconbadge . 0
        } {can't use "0" as icon badge} NONE
        error {
            unset -nocomplain ::tk::icons::base_icon(.)
            wm iconbadge . 3
        } {::tk::icons::base_icon(.) must be set on X11} NONE
        error {wm iconbadge .} {wrong # args: should be "wm iconbadge window badge"} {TCL WRONGARGS}
    }

    subcommand iconbitmap {
        synopsis {wm iconbitmap WINDOW ?BITMAP?}
        summary {Gives or sets a bitmap for the icon of a toplevel.}
        description {A bitmap name of Tk, such as `info`, or `@FILE`. With BITMAP, sets the value. With no BITMAP, gives it. ztk stores the value with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm iconbitmap .t info
            wm iconbitmap .t
        } {info}
        error {wm iconbitmap .t bogus} {bitmap "bogus" not defined} NONE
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
        description {A bitmap name of Tk, such as `info`. With BITMAP, sets the value. With no BITMAP, gives it. ztk stores the value with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm iconmask .t info
            wm iconmask .t
        } {info}
        error {wm iconmask .t a b} {wrong # args: should be "wm iconmask window ?bitmap?"} {TCL WRONGARGS}
    }

    subcommand iconname {
        synopsis {wm iconname WINDOW ?NAME?}
        summary {Gives or sets the name under the icon of a toplevel.}
        description {The text that the platform shows with the icon of the window. With NAME, sets the value. With no NAME, gives it. ztk stores the value with no effect on the window.}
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
        returns {An empty string.}
        example {
            toplevel .t
            image create photo ic -width 16 -height 16
            wm iconphoto .t ic
        } {}
        error {wm iconphoto .t} {wrong # args: should be "wm iconphoto window ?-default? image1 ?image2 ...?"} {TCL WRONGARGS}
        error {wm iconphoto .t noimage} {can't use "noimage" as iconphoto: not a photo image} NONE
        option -default {
            type {flag}
            summary {Also gives the photos to the backend as the default icon of the application.}
        }
    }

    subcommand iconposition {
        synopsis {wm iconposition WINDOW ?X Y?}
        summary {Gives or sets the place of the icon of a toplevel on the screen.}
        description {A hint for the window manager. ztk stores the values with no effect.}
        returns {A list of two values, or an empty string.}
        example {
            toplevel .t
            wm iconposition .t 5 6
            wm iconposition .t
        } {5 6}
        error {wm iconposition .t 1} {wrong # args: should be "wm iconposition window ?x y?"} {TCL WRONGARGS}
        error {wm iconposition .t x 1} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {wm iconposition .t x 1} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }

    subcommand iconwindow {
        synopsis {wm iconwindow WINDOW ?WINDOW2?}
        summary {Gives or sets a widget to show as the icon of a toplevel.}
        description {In Tk, the window manager shows WINDOW2 in place of the icon. With WINDOW2, sets the value. With no WINDOW2, gives it. As in Tk on X11, WINDOW2 leaves the screen, and `wm state WINDOW2` gives `icon`. An icon window that another one replaces becomes withdrawn. ztk shows no icon window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm iconwindow .t .
            wm iconwindow .t
        } {.}
        error {wm iconwindow .t a b} {wrong # args: should be "wm iconwindow window ?pathName?"} {TCL WRONGARGS}
    }

    subcommand manage {
        synopsis {wm manage WINDOW}
        summary {Makes a frame a toplevel, with its children, in a window of its own.}
        description {
            WINDOW leaves the geometry manager of its parent and gets a window of the platform, at its requested size, with the title of its name. Its path name, its children, their bindings, and their options stay, so an app moves a panel to a window of its own with no new widgets, and `wm forget` puts it back. Then the subcommands of `wm` work on WINDOW as on a toplevel, and `winfo toplevel` of a child gives WINDOW. WINDOW and its mapped widgets get `<Unmap>`, then `<Map>` in the new window.

            WINDOW is a `frame`, a `labelframe`, or a widget of `toplevel` after `wm forget`. A toplevel, and `.`, are left as they are. Another widget, also a `ttk::frame`, gives an error, as in Tk 8.6.

            On the web, the window has no canvas, as for a second `toplevel`.
        }
        returns {An empty string.}
        example {
            # A panel that tears off to a window of its own and docks again.
            frame .panel -relief groove -borderwidth 2
            label .panel.title -text Tools
            button .panel.tear -text "Tear off" -command tear
            pack .panel.title .panel.tear -fill x
            pack .panel -side left -fill y
            proc tear {} {
                wm manage .panel
                wm title .panel Tools
                wm protocol .panel WM_DELETE_WINDOW dock
                .panel.tear configure -text Dock -command dock
            }
            proc dock {} {
                wm forget .panel
                pack .panel -side left -fill y
                .panel.tear configure -text "Tear off" -command tear
            }
            tear
            update
            set a [list [winfo toplevel .panel.tear] [wm title .panel]]
            dock
            update
            lappend a [winfo toplevel .panel.tear] [winfo manager .panel]
        } {.panel Tools . pack}
        error {
            button .b
            wm manage .b
        } {window ".b" is not manageable: must be a frame, labelframe or toplevel} NONE
    }

    subcommand maxsize {
        synopsis {wm maxsize WINDOW ?WIDTH HEIGHT?}
        summary {Gives or sets the largest size of a toplevel.}
        description {The window is never larger than WIDTH and HEIGHT pixels, or grid units for a window with `wm grid`: a larger size of `wm geometry` or of the content becomes this size at the next idle time. With no size, gives the current maximum. The default is the size of the screen.}
        returns {A list of two integers, or an empty string.}
        example {
            toplevel .t
            wm maxsize .t 300 200
            wm maxsize .t
        } {300 200}
        error {wm maxsize .t 1} {wrong # args: should be "wm maxsize window ?width height?"} {TCL WRONGARGS}
        error {wm maxsize .t x 1} {expected integer but got "x"} NONE -tcl 8.6
        error {wm maxsize .t x 1} {expected screen distance but got "x"} NONE -tcl 9.1
    }

    subcommand minsize {
        synopsis {wm minsize WINDOW ?WIDTH HEIGHT?}
        summary {Gives or sets the smallest size of a toplevel.}
        description {The window is never smaller than WIDTH and HEIGHT pixels, or grid units for a window with `wm grid`: a smaller size of `wm geometry` or of the content becomes this size at the next idle time. With no size, gives the size that the script set, 1 1 by default. With no size set, the user cannot make the window smaller than the size that its content requests, so the content is never cut off; Tk has 1 1 there. A toplevel whose geometry does not propagate, as after `pack propagate . 0`, has the least size of Tk.}
        returns {A list of two integers, or an empty string.}
        example {
            toplevel .t
            wm minsize .t 50 40
            wm minsize .t
        } {50 40}
        error {wm minsize .t 1} {wrong # args: should be "wm minsize window ?width height?"} {TCL WRONGARGS}
        error {wm minsize .t x 1} {expected integer but got "x"} NONE -tcl 8.6
        error {wm minsize .t x 1} {expected screen distance but got "x"} NONE -tcl 9.1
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
        description {A hint for the window manager. With WHO, sets the value. With no WHO, gives it. ztk stores the value with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm positionfrom .t user
            wm positionfrom .t
        } {user}
        error {wm positionfrom .t bogus} {bad argument "bogus": must be program or user} {TCL LOOKUP INDEX argument bogus}
    }

    subcommand protocol {
        synopsis {wm protocol WINDOW ?NAME? ?SCRIPT?}
        summary {Gives or sets the script for a request of the window manager, such as a click on the close button.}
        description {ztk keeps the script of each protocol and runs the one of `WM_DELETE_WINDOW`, the request to close the window. With a script for it, a close request runs the script. With no script, a close request destroys the window. With NAME and SCRIPT, sets the script, and an empty SCRIPT removes it. With NAME, gives its script. With no NAME, gives the names of the protocols that have a script, the newest first.}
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
        description {A hint for the window manager. With WHO, sets the value. With no WHO, gives it. ztk stores the value with no effect on the window.}
        returns {The value, or an empty string.}
        example {
            toplevel .t
            wm sizefrom .t program
            wm sizefrom .t
        } {program}
        error {wm sizefrom .t bogus} {bad argument "bogus": must be program or user} {TCL LOOKUP INDEX argument bogus}
    }

    subcommand stackorder {
        synopsis {wm stackorder WINDOW ?isabove|isbelow OTHER?}
        summary {Gives the toplevels in the stacking order, from the bottom to the top, or compares two toplevels.}
        description {
            With one WINDOW, gives the toplevels on the screen that are WINDOW or its descendants, from the bottom of the stacking order. A toplevel that is withdrawn or iconic, or that the next idle time has not mapped yet, is not in the list. A new or deiconified toplevel goes on top, `raise` puts a toplevel on top with its transients above it, and `lower` puts it at the bottom. A toplevel with override-redirect stays above the others until a `lower`, as on X11.

            With `isabove` or `isbelow` (or a unique short form), gives 1 when WINDOW is above or below the toplevel OTHER. Both must be on the screen.
        }
        returns {A list of widget names, or 0 or 1.}
        example {
            toplevel .t
            update
            raise .
            wm stackorder .
        } {.t .}
        example {
            toplevel .u
            update
            wm stackorder .u isabove .
        } 1
        error {wm stackorder . is .} {ambiguous argument "is": must be isabove or isbelow} NONE
        error {wm stackorder . isabove} {wrong # args: should be "wm stackorder window ?isabove|isbelow window?"} {TCL WRONGARGS}
    }

    subcommand state {
        synopsis {wm state WINDOW ?STATE?}
        summary {Gives or sets the state of a toplevel: normal, iconic, withdrawn, or zoomed.}
        description {`normal` shows the window, `iconic` makes it an icon, `withdrawn` removes it from the screen, and `zoomed` maximizes it on a backend that has the zoomed state. `icon` is the same as `iconic`. With no STATE, gives the current state. The message of a bad STATE lists `zoomed` on Windows and macOS, and not on Linux, as in Tk.}
        returns {The state, or an empty string.}
        example {
            toplevel .t
            wm state .t withdrawn
            set a [wm state .t]
            wm state .t normal
            list $a [wm state .t]
        } {withdrawn normal}
        error {wm state .t normal extra} {wrong # args: should be "wm state window ?state?"} {TCL WRONGARGS}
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
        error {wm transient .t .t} {setting ".t" as master creates a transient/master cycle} {TK WM TRANSIENT SELF} -tcl 8.6
        error {wm transient .t .t} {can't set ".t" as container: would cause management loop} {TK WM TRANSIENT SELF} -tcl 9.1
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
