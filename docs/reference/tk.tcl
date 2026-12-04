# The reference of the command tk. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command tk {
    area widgets
    kind command
    since 1.0.0-beta.1
    synopsis {tk SUBCOMMAND ?ARG ...?}
    summary {Gives and sets facts of the app: its name, its scale, its windowing system, and the state of the input.}
    description {
        The subcommands of `tk` work on the app as a whole. Some give facts of the platform, such as `tk windowingsystem` and `tk touchscreen`. Others keep a state for the scripts of Tk, such as `tk busy` and `tk caret`, with less effect in ztk than in Tk. The page of each subcommand says what has an effect.

        `tk appdata`, `tk insets`, and `tk touchscreen` are subcommands of ztk for apps on phones and other platforms. Tk 8.6.16 does not have them.

        A short form of a subcommand works when it matches one subcommand only, such as `tk appn` for `tk appname`. `tk app` is an error, because it matches `appdata` and `appname`.

        `tk` is a namespace ensemble, as in Tk. Each subcommand is a command of the namespace `::tk`, such as `::tk::appname`, and a script can add a subcommand to the map of the ensemble.
    }
    difference {`tk print` of Tk 9 does not exist. With `--tcl 8.6`, `tk systray` and `tk sysnotify` do not exist, as in Tk 8.6.16.}
    difference {`tk a` and `tk app` are errors, because `appdata` is a subcommand too. In Tk 8.6.16 they are `tk appname`.}
    difference {A wrong count of arguments of a subcommand gives the usage with `tk`, such as `tk appname ?newName?`, also when a script calls `::tk::appname` itself. Tk 8.6.16 gives `::tk::appname ?newName?` for such a call.}
    see {{tk scaling} {tk windowingsystem} {tk appname}}
    example {expr {[tk windowingsystem] in {x11 win32 aqua}}} 1
    error {tk} {wrong # args: should be "tk subcommand ?arg ...?"} {TCL WRONGARGS}
    example {
        namespace eval ::compat {proc noop {args} {return ok}}
        set map [namespace ensemble configure ::tk -map]
        namespace ensemble configure ::tk -map [dict merge $map {systray ::compat::noop}]
        set r [tk systray create]
        namespace ensemble configure ::tk -map $map
        set r
    } ok -tcl 8.6 -note {A script adds a subcommand to the map, as tkchat does for Tk 8.6.}
    error {tk print .} {unknown or ambiguous subcommand "print": must be appdata, appname, busy, caret, fontchooser, inactive, insets, scaling, sysnotify, systray, touchscreen, useinputmethods, or windowingsystem} {TCL LOOKUP SUBCOMMAND print} -tcl 9.1
    error {tk print .} {unknown or ambiguous subcommand "print": must be appdata, appname, busy, caret, fontchooser, inactive, insets, scaling, touchscreen, useinputmethods, or windowingsystem} {TCL LOOKUP SUBCOMMAND print} -tcl 8.6

    subcommand systray {
        tcl 9.1
        synopsis {tk systray create -image IMAGE ?-text TEXT? ?-button1 SCRIPT? ?-button3 SCRIPT?}
        synopsis {tk systray configure ?OPTION? ?VALUE OPTION VALUE ...?}
        synopsis {tk systray exists}
        synopsis {tk systray destroy}
        summary {Puts one icon of the app in the tray of the system, as in Tk 9.}
        description {
            `create` makes the icon with a photo image, a tooltip TEXT, and the scripts of a click of button 1 and of button 3. An app has one icon. `configure` gives all the options, gives one, or changes some. `exists` gives 1 when the icon exists. `destroy` removes it.

            The icon is a tray of `ztk::tray`, where the platform has a tray (`ztk::has tray`). A click runs -button1, and the click that opens the menu of a tray runs -button3. Where the platform has no tray, the options are kept and no icon shows. `ztk::tray` has more: a menu of the icon and a template image.
        }
        returns {An empty string, the options, or a boolean.}
        difference {The messages of the errors are of ztk. Tk 9 is not on the test machine to compare them.}
        example {
            image create photo trayicon -width 16 -height 16
            tk systray create -image trayicon -text Ready -button1 {set ::clicked 1}
            list [tk systray exists] [tk systray configure -text]
        } {1 Ready}
        example {
            tk systray destroy
            tk systray exists
        } 0
        error {tk systray create -text Ready} {wrong # args: should be "tk systray create -image image ?-text text? ?-button1 callback? ?-button3 callback?"} {TCL WRONGARGS}
        error {tk systray configure} {no system tray icon exists} {TK SYSTRAY NONE}
        error {tk systray bogus} {bad subcommand "bogus": must be configure, create, destroy, or exists} {TCL LOOKUP INDEX subcommand bogus}
    }

    subcommand sysnotify {
        tcl 9.1
        synopsis {tk sysnotify TITLE MESSAGE}
        summary {Shows a notification of the system, as in Tk 9.}
        description {
            ztk checks the words and shows no notification yet: a script of Tk 9 that calls it runs on. The notifications of each platform are the second step of issue 1065.
        }
        returns {An empty string.}
        difference {No notification shows. Tk 9 shows one on each platform.}
        example {tk sysnotify Done {The file is saved.}} {}
        error {tk sysnotify Done} {wrong # args: should be "tk sysnotify title message"} {TCL WRONGARGS}
    }

    subcommand appname {
        synopsis {tk appname ?NEWNAME?}
        summary {Gives or sets the name of the app.}
        description {
            At the start the name is the name of the script file, as in wish: the last name of its path, with no extension on Windows (`editor` for `C:\apps\editor.tcl`, `editor.tcl` on Linux and macOS). With no script, it is `ztk`. With NEWNAME, sets the name and gives it.
        }
        returns {The name of the app.}
        difference {ztk does not make the name unique among the apps of the display, and `send` reaches only the app of the caller.}
        example {tk appname editor} editor
        example {tk appname editor; tk appname} editor
        error {tk appname a b} {wrong # args: should be "tk appname ?newName?"} {TCL WRONGARGS}
    }

    subcommand scaling {
        synopsis {tk scaling ?FACTOR?}
        summary {Gives or sets the count of pixels in one point.}
        description {
            The factor converts points and other units of length to pixels, such as the size of a font in points and a distance such as `1i`. The default is 1.3333333333333333: 96 pixels for each inch. The pixels are logical pixels, and the backend draws each one with the scale of the screen.

            With FACTOR, sets the factor and lays out each widget again. FACTOR must be more than 0 and at most 100.
        }
        returns {The factor, or an empty string after a change.}
        difference {The default is 1.3333333333333333 on each platform. Tk 8.6.16 on X11 gets the factor from the size of the screen.}
        difference {A FACTOR of 0 or less, or more than 100, is an error. Tk 8.6.16 accepts it.}
        example {
            set px [winfo pixels . 1i]
            tk scaling 2.0
            list $px [winfo pixels . 1i] [tk scaling]
        } {96 144 2.0}
        error {tk scaling big} {expected floating-point number but got "big"} {TCL VALUE NUMBER}
        error {tk scaling 0} {expected floating-point number but got "0"} {TCL VALUE NUMBER}
        error {tk scaling -displayof .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand windowingsystem {
        synopsis {tk windowingsystem}
        summary {Gives the name of the windowing system of the app.}
        description {
            Gives the value of Tk for the platform of the program: `win32` on Windows, `aqua` on macOS, and `x11` on Linux and BSD, with X11 or with Wayland. Tk has no value for iOS, Android, or the web, and there the result is `x11`, the value that a script of Tk treats as the general case. The flag `--windowingsystem NAME` of the `ztk` program sets another name, such as `x11` on macOS for a script that has only its X11 path.

            A script that runs its `aqua` or `win32` path can use parts of Tk that ztk does not have, such as the themes `aqua` and `vista` of ttk, the colors of the system such as `systemButtonFace`, and the attributes `-modified` and `-toolwindow` of `wm attributes`. `ztk::platform` gives the backend itself, such as `wayland` or `web`.
        }
        returns {`x11`, `win32`, or `aqua`, or the name of `--windowingsystem`.}
        difference {On iOS, Android, and the web the result is `x11`. Tk 8.6.16 does not run there.}
        example {expr {[tk windowingsystem] in {x11 win32 aqua}}} 1
        error {tk windowingsystem x} {wrong # args: should be "tk windowingsystem"} {TCL WRONGARGS}
    }

    subcommand appdata {
        synopsis {tk appdata}
        summary {Gives the folder of the platform for the data of the app.}
        description {
            Gives the folder where the backend keeps the files of the app, such as the folder of the app on a phone. In the jail of a root folder, the path is from the root. A backend with no such folder gives an empty string, as the headless backend does.
        }
        returns {A path, or an empty string.}
        since 1.0.0-beta.4
        example {tk appdata} {} -note {The headless backend has no folder for the data of the app.}
        error {tk appdata x} {wrong # args: should be "tk appdata"} {TCL WRONGARGS}
    }

    subcommand insets {
        synopsis {tk insets ?WINDOW?}
        summary {Gives the parts of a toplevel under the bars of the system and the soft keyboard.}
        description {
            Gives a dict with the keys `top`, `left`, `bottom`, `right`, and `keyboard`. Each value is a count of logical pixels at that side of the toplevel WINDOW, `.` by default, from the last change of the platform. A phone has bars of the system at the top and the bottom, and its soft keyboard covers the bottom. A desktop backend gives 0 for each.
        }
        returns {A dict of five counts of pixels.}
        since 1.0.0-beta.4
        example {tk insets} {top 0 left 0 bottom 0 right 0 keyboard 0}
        error {
            button .b
            tk insets .b
        } {window ".b" isn't a top-level window} {TK LOOKUP TOPLEVEL .b}
        error {tk insets .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand touchscreen {
        synopsis {tk touchscreen}
        summary {Tells if the backend has a touch screen.}
        description {
            Gives 1 on a platform with a touch screen, such as a phone, and 0 on the others. An app can use it to make its widgets larger for a finger.
        }
        returns {1 or 0.}
        since 1.0.0-beta.4
        example {tk touchscreen} 0
        error {tk touchscreen x} {wrong # args: should be "tk touchscreen"} {TCL WRONGARGS}
    }

    subcommand busy {
        synopsis {tk busy WINDOW ?-option VALUE ...?}
        synopsis {tk busy hold WINDOW ?-option VALUE ...?}
        synopsis {tk busy forget WINDOW}
        synopsis {tk busy status WINDOW}
        synopsis {tk busy current ?PATTERN?}
        synopsis {tk busy cget WINDOW OPTION}
        synopsis {tk busy configure WINDOW ?OPTION VALUE ...?}
        summary {Marks a window as busy, and gives the busy windows.}
        description {
            `hold` marks WINDOW as busy, and `tk busy WINDOW` is the same. `forget` removes the mark. `status` gives 1 for a busy window and 0 for another. `current` gives the busy windows whose path matches the glob PATTERN, each window by default.

            In ztk the mark is a state for scripts only. A busy window and its children still get the input of the user, and the pointer keeps its cursor. `cget` and `configure` accept their words and give an empty string.
        }
        returns {1 or 0 for `status`, a list of windows for `current`, and else an empty string.}
        difference {A busy window gets the input of the user, and the cursor does not change. Tk 8.6.16 puts a transparent window over it that gets the input and shows the cursor `watch`.}
        example {
            frame .work
            tk busy hold .work
            list [tk busy status .work] [tk busy current]
        } {1 .work}
        example {
            frame .w2
            tk busy .w2
            tk busy forget .w2
            tk busy status .w2
        } 0
        error {tk busy stop .} {bad option "stop": must be cget, configure, current, forget, hold, or status} {TCL LOOKUP INDEX option stop}
    }

    subcommand caret {
        synopsis {tk caret WINDOW ?-x X? ?-y Y? ?-height HEIGHT?}
        summary {Gives or sets the place of the text cursor of a window, for the input methods and the screen readers.}
        description {
            With no option, gives a dict of `-height`, `-x`, and `-y`, each 0 at the start. With one option, gives its value. With options and values, sets them. In ztk the values are stored for the script only. ztk does not give them to the platform.
        }
        returns {A dict, a value, or an empty string.}
        difference {The values are stored with no effect. On Tk 8.6.16 they place the window of the input method.}
        example {tk caret .} {-height 0 -x 0 -y 0}
        example {
            tk caret . -x 10 -y 20 -height 16
            tk caret . -y
        } 20
        error {tk caret .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }

    subcommand fontchooser {
        synopsis {tk fontchooser configure ?-option ?VALUE ...??}
        synopsis {tk fontchooser show}
        synopsis {tk fontchooser hide}
        summary {Shows the font dialog of the platform, and keeps its options.}
        description {
            `configure` gives or sets the options `-parent`, `-title`, `-font`, and `-command`, and gives `-visible`, 1 while the dialog shows. With no option it gives each option and its value.

            On Windows and macOS, `show` runs the font dialog of the platform to its end, with `-font` as the first choice. A chosen font goes in `-font`, the script of `-command` runs with the font appended, and `-parent` gets the virtual event `<<TkFontchooserFontChanged>>`. The parent gets `<<TkFontchooserVisibility>>` when the dialog opens and closes.

            The other backends, also the headless backend and the web build, have no font dialog: `show` sets `-visible` to 1 and sends `<<TkFontchooserVisibility>>`, and `hide` sets it to 0.
        }
        returns {The options, a value, or an empty string.}
        difference {With no font dialog of the backend, `show` shows no dialog. Tk 8.6.16 on X11 shows a dialog of its own.}
        example {
            tk fontchooser configure -title "Text font"
            tk fontchooser configure -title
        } {Text font}
        example {
            tk fontchooser show
            tk fontchooser configure -visible
        } 1 -note {The headless backend has no font dialog, so `show` only sets `-visible`.}
        error {tk fontchooser configure -size 12} {bad option "-size": must be -command, -font, -parent, or -title} {TK LOOKUP OPTION -size}
        error {tk fontchooser open} {unknown or ambiguous subcommand "open": must be configure, hide, or show} {TCL LOOKUP SUBCOMMAND open}
    }

    subcommand inactive {
        synopsis {tk inactive ?-displayof WINDOW?}
        synopsis {tk inactive ?-displayof WINDOW? reset}
        summary {Gives the time since the last input of the user.}
        description {
            In ztk the result is always 0, and `reset` gives an empty string.
        }
        returns {0, or an empty string for `reset`.}
        difference {The result is 0. Tk 8.6.16 on X11 gives the milliseconds since the last input, or -1 when the system does not track it.}
        example {tk inactive} 0
        example {tk inactive reset} {}
        noerrors {ztk accepts each word.}
    }

    subcommand useinputmethods {
        synopsis {tk useinputmethods ?-displayof WINDOW? ?BOOLEAN?}
        summary {Gives or sets a flag for the use of input methods.}
        description {
            The flag is 0 at the start. With BOOLEAN, sets the flag and gives it. In ztk the flag is stored with no effect.
        }
        returns {1 or 0.}
        difference {The flag is stored with no effect, and it is 0 at the start. On Tk 8.6.16 on X11 it is 1 when the display has an input method, and it turns the input method on and off.}
        example {tk useinputmethods} 0
        example {tk useinputmethods yes} 1
        error {tk useinputmethods maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
}
