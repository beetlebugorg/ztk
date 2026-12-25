# The reference of the command tk. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command tk {
    area system
    kind command
    since 1.0.0-beta.1
    synopsis {tk SUBCOMMAND ?ARG ...?}
    summary {Gives and sets facts of the app: its name, its scale, its windowing system, and the state of the input.}
    description {
        The subcommands of `tk` work on the app as a whole. Some give facts of the platform, such as `tk windowingsystem` and `tk touchscreen`. Others keep a state for the scripts of Tk, such as `tk busy` and `tk caret`, with less effect in ztk than in Tk. The page of each subcommand says what has an effect.

        `tk appdata`, `tk documents`, `tk insets`, and `tk touchscreen` are subcommands of ztk for apps on phones and other platforms. Tk 8.6.16 does not have them.

        A short form of a subcommand works when it matches one subcommand only, such as `tk appn` for `tk appname`. `tk app` is an error, because it matches `appdata` and `appname`.
    }
    difference {`tk print` of Tk 9 does not exist, also with `--tcl 9.1`.}
    difference {A short form of a subcommand of ztk, such as `tk ins` for `tk insets`, is an error, and the error lists only the subcommands of Tk. A unique short form of a subcommand of Tk works, as in Tk 8.6.16.}
    difference {Some errors still have the `-errorcode` `NONE`, except a wrong count of arguments. Tk 8.6.16 gives codes such as `TCL LOOKUP SUBCOMMAND` and `TK LOOKUP WINDOW`.}
    see {{tk scaling} {tk windowingsystem} {tk appname}}
    example {expr {[tk windowingsystem] in {x11 win32 aqua}}} 1
    error {tk} {wrong # args: should be "tk subcommand ?arg ...?"} {TCL WRONGARGS}
    error {tk print .} {unknown or ambiguous subcommand "print": must be appname, busy, caret, fontchooser, inactive, scaling, useinputmethods, or windowingsystem} {TCL LOOKUP SUBCOMMAND print} -tcl 8.6
    error {tk print .} {unknown or ambiguous subcommand "print": must be appname, attribtable, busy, caret, fontchooser, inactive, scaling, sysnotify, systray, useinputmethods, or windowingsystem} {TCL LOOKUP SUBCOMMAND print} -tcl 9.1

    subcommand accessible {
        synopsis {tk accessible SUBCOMMAND PATHNAME ?VALUE?}
        summary {Sets and gives the texts of a widget for a screen reader, as Tk 9.1 does.}
        description {
            The same texts as `ztk::accessible`, so a script for Tk 9.1 runs unchanged. `set_acc_KEY PATHNAME VALUE` sets a text and `get_acc_KEY PATHNAME` gives it, where KEY is `name`, `description`, `role`, `value`, `state`, `action`, or `help`. `add_acc_object`, `emit_focus_change`, and `emit_selection_change` check the path only: ztk adds each widget to the tree of the screen reader and tells it about each change itself. `check_screenreader` gives 1 when the backend gives the tree to a screen reader, else 0.
        }
        returns {The text for `get_acc_KEY`, 0 or 1 for `check_screenreader`, else an empty string.}
        example {tk accessible set_acc_name . Main; tk accessible get_acc_name .} Main
        error {tk accessible get_acc_name .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        error {tk accessible} {wrong # args: should be "tk accessible subcommand ?arg ...?"} {TCL WRONGARGS}
    }

    subcommand appname {
        synopsis {tk appname ?NEWNAME?}
        summary {Gives or sets the name of the app.}
        description {
            At the start the name is the name of the script file, as in wish: the last name of its path, with no extension on Windows (`editor` for `C:\apps\editor.tcl`, `editor.tcl` on Linux and macOS). With no script, it is `ztk`. With NEWNAME, sets the name and gives it. `winfo name .` gives the same name. A delete of the command `send` removes the app from a shared display, and NEWNAME makes the command again, as in Tk.
        }
        returns {The name of the app.}
        difference {Only on a shared headless display (`ZTK_HEADLESS_DISPLAY`, Linux) does ztk make the name unique among the apps, with ` #2` and so on, and does `send` reach the other apps. On each other display `send` reaches only the app of the caller.}
        example {tk appname editor} editor
        example {tk appname editor; tk appname} editor
        error {tk appname a b} {wrong # args: should be "tk appname ?newName?"} {TCL WRONGARGS}
    }

    subcommand attribtable {
        tcl 9.1
        synopsis {tk attribtable TABLENAME}
        summary {Makes a command that keeps attributes for each window, as Tk 9.1 does.}
        description {
            With Tcl 9, as in Tk 9.1. Makes the command TABLENAME, in the current namespace when the name is not qualified, and gives its full name. A table of the same name goes first, with its attributes. `TABLENAME set PATHNAME NAME VALUE ?NAME VALUE ...?` sets attributes of a window. `TABLENAME get PATHNAME ?NAME ?DEFAULT??` gives one value, or DEFAULT, or an empty string; with no NAME it gives each name and value. `unset PATHNAME NAME ?NAME ...?` removes attributes, `clear PATHNAME` removes each attribute of the window, `exists PATHNAME ?NAME?` gives 1 or 0, `names PATHNAME` gives the names, and `pathnames` gives the windows with attributes. The delete of a window removes its attributes, and the delete of TABLENAME removes the table.
        }
        returns {The full name of the command.}
        difference {Tk 8.6.16 has no `tk attribtable`.}
        example {tk attribtable table} ::table
        example {tk attribtable table; table set . saved yes; table get . saved} yes
        example {tk attribtable table; table get . saved no} no
        example {tk attribtable table; frame .f; table set .f a 1 b 2; destroy .f; table pathnames} {}
        error {tk attribtable} {wrong # args: should be "tk attribtable tableName"} {TCL WRONGARGS}
        error {tk attribtable table; table get .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        error {tk attribtable table; table set . a} {wrong # args: should be "table set pathName name value ?name value ...?"} {TCL WRONGARGS}
    }

    subcommand scaling {
        synopsis {tk scaling ?FACTOR?}
        summary {Gives or sets the count of pixels in one point.}
        description {
            The factor converts points and other units of length to pixels, such as the size of a font in points and a distance such as `1i`. The default is 1.3333333333333333: 96 pixels for each inch. The pixels are logical pixels, and the backend draws each one with the scale of the screen.

            With FACTOR, sets the factor and lays out each widget again. A FACTOR less than 0.01 becomes 0.01, and a FACTOR more than 100 becomes 100. `-displayof` names a window of the display.

            With Tcl 9, the helpers of the library of Tk 9 work from this factor: `tk::ScalingPct` gives the factor as a percent of 96 dpi, to the nearest step of 25, and keeps it in `::tk::scalingPct`, and `tk::ScaleNum NUM` gives NUM times the factor times 0.75, rounded. At the default factor they give 100 and NUM, because the backend already scales the logical pixels to the screen: a size of a script for Tk 9 is not scaled two times.
        }
        returns {The factor, or an empty string after a change.}
        difference {The default is 1.3333333333333333 on each platform. Tk 8.6.16 on X11 gets the factor from the size of the screen.}
        example {
            set px [winfo pixels . 1i]
            tk scaling 2.0
            list $px [winfo pixels . 1i] [tk scaling]
        } {96 144 2.0}
        error {tk scaling big} {expected floating-point number but got "big"} NONE
        error {tk scaling -displayof} {value for "-displayof" missing} NONE
        error {tk scaling 1 2} {wrong # args: should be "tk scaling ?-displayof window? ?factor?"} {TCL WRONGARGS}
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
            Gives the folder where the files of the app go: the folder of the app on a phone, and on a desktop the data folder of the user with the name of the app, also with `--headless`: `$XDG_DATA_HOME/NAME` or `~/.local/share/NAME` on Linux and the BSDs, `~/Library/Application Support/NAME` on macOS, and `%APPDATA%\NAME` on Windows. NAME is the name of the script with no extension. The command makes no folder. In the jail of a root folder, the path is from the root. With no such folder, such as with no `HOME`, and in the web build, it gives an empty string.
        }
        returns {A path, or an empty string.}
        since 1.0.0-beta.4
        example {file tail [tk appdata]} examples -note {The examples of this page run as the script `examples.tcl`.}
        error {tk appdata x} {wrong # args: should be "tk appdata"} {TCL WRONGARGS}
    }

    subcommand documents {
        synopsis {tk documents}
        summary {Gives the documents folder of the user.}
        description {
            Gives the folder for the documents that the user sees and keeps: on iOS the folder `Documents` of the app, which the Files app shows when the app has `ztk bundle --documents`; on a desktop the known folder Documents on Windows, `~/Documents` on macOS, and `$XDG_DOCUMENTS_DIR` or `~/Documents` on Linux and the BSDs. The command makes no folder. In the jail of a root folder, the path is from the root, and a folder out of the root gives an empty string, because the file commands cannot reach it. In the web build it is `/documents`, a folder in memory that the page saves in IndexedDB. An iOS app with no `--documents` and an Android app give an empty string.
        }
        returns {A path, or an empty string.}
        since 1.0.0-beta.17
        example {string is list [tk documents]} 1
        error {tk documents x} {wrong # args: should be "tk documents"} {TCL WRONGARGS}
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
        } {window ".b" isn't a top-level window} NONE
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
        synopsis {tk busy busywindow WINDOW}
        summary {Marks a window as busy, and gives the busy windows.}
        description {
            `hold` marks WINDOW as busy, and `tk busy WINDOW` is the same. `forget` removes the mark. `status` gives 1 for a busy window and 0 for another. `current` gives the busy windows whose path matches the glob PATTERN, each window by default.

            In Tcl 9.1 mode, `hold` gives the path of the cover window, as Tk 9 does: `._Busy` for `.`, `.top._Busy` for a toplevel `.top`, and `.f_Busy` for another window `.f`. `busywindow` gives the same path for a busy window, and an empty string for another window.

            In ztk the mark is a state for scripts only. A busy window and its children still get the input of the user, and the pointer keeps its cursor. `cget` and `configure` accept their words and give an empty string.
        }
        returns {1 or 0 for `status`, a list of windows for `current`, the path of the cover for `busywindow` and, in Tcl 9.1 mode, for `hold`, and else an empty string.}
        difference {A busy window gets the input of the user, and the cursor does not change. Tk 8.6.16 puts a transparent window over it that gets the input and shows the cursor `watch`.}
        difference {`hold`, `forget`, and `status` do not check that WINDOW exists. Tk 8.6.16 gives `bad window path name`.}
        difference {`tk busy cget WINDOW -cursor` gives an empty string. Tk 8.6.16 gives `watch`.}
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
        example {
            frame .w3
            list [tk busy hold .w3] [tk busy busywindow .w3] [tk busy busywindow .]
        } {.w3_Busy .w3_Busy {}} -tcl 9.1
        error {tk busy stop .} {bad option "stop": must be cget, configure, current, forget, hold, or status} {TCL LOOKUP INDEX option stop} -tcl 8.6
        error {tk busy stop .} {bad option "stop": must be busywindow, cget, configure, current, forget, hold, or status} {TCL LOOKUP INDEX option stop} -tcl 9.1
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
        error {tk caret . -size 2} {bad caret option "-size": must be -x, -y, or -height} NONE
        error {tk caret} {wrong # args: should be "tk caret window ?-x x? ?-y y? ?-height height?"} {TCL WRONGARGS}
        option -x {
            type {integer}
            summary {Sets the x of the caret.}
        }
        option -y {
            type {integer}
            summary {Sets the y of the caret.}
        }
        option -height {
            type {integer}
            summary {Sets the height of the caret.}
        }
    }

    subcommand fontchooser {
        synopsis {tk fontchooser configure ?-option ?VALUE ...??}
        synopsis {tk fontchooser show}
        synopsis {tk fontchooser hide}
        summary {Shows the font dialog of the platform, and keeps its options.}
        description {
            `configure` gives or sets the options `-parent`, `-title`, `-font`, and `-command`, and gives `-visible`, 1 while the dialog shows. With no option it gives each option and its value.

            On Windows, `show` runs the font dialog of the platform to its end, with `-font` as the first choice. A chosen font goes in `-font`, the script of `-command` runs with the font appended, and `-parent` gets the virtual event `<<TkFontchooserFontChanged>>`. The parent gets `<<TkFontchooserVisibility>>` when the dialog opens and closes.

            On macOS, `show` shows the font panel of the system and returns at once, as in Tk. The panel stays open until `hide` or a close by the user. Each change in the panel sets `-font`, runs `-command` with the font appended, and sends `<<TkFontchooserFontChanged>>` to `-parent`. A change of `-font` or `-title` goes to the open panel. The effects of the panel give underline and overstrike.

            The other backends, also X11, Wayland, the headless backend, and the web build, show the font dialog that ztk draws, as Tk on X11 does. `show` returns at once, and the dialog stays until OK, Cancel, or `hide`. It has a list of the font families, the styles, and the sizes, a field over each list, the effects underline and overstrike, and a sample. OK and Apply set `-font`, run `-command` with the font appended, and send `<<TkFontchooserFontChanged>>` to `-parent`. Apply shows only when `-command` is set.
        }
        returns {The options, a value, or an empty string.}
        difference {`-font` is an empty string at the start. Tk 8.6.16 gives `TkDefaultFont`.}
        example {
            tk fontchooser configure -title "Text font"
            tk fontchooser configure -title
        } {Text font}
        example {
            tk fontchooser show
            tk fontchooser configure -visible
        } 1 -note {The headless backend has no font dialog, so `show` only sets `-visible`.}
        error {tk fontchooser configure -size 12} {bad option "-size": must be -parent, -title, -font, -command, or -visible} {TCL LOOKUP INDEX option -size}
        error {tk fontchooser configure -parent . -title} {value for "-title" missing} {TK FONTDIALOG VALUE}
        error {tk fontchooser configure -visible 1} {cannot change read-only option "-visible": use the show or hide command} {TK FONTDIALOG READONLY}
        error {tk fontchooser configure -parent .nosuch} {bad window path name ".nosuch"} {TK LOOKUP WINDOW .nosuch}
        error {tk fontchooser open} {unknown or ambiguous subcommand "open": must be configure, hide, or show} NONE
    }

    subcommand inactive {
        synopsis {tk inactive ?-displayof WINDOW?}
        synopsis {tk inactive ?-displayof WINDOW? reset}
        summary {Gives the time since the last input of the user.}
        description {
            The result is the milliseconds since the last input event of the user in the app: a key, a pointer event, a wheel step, or a touch. With no input yet, the time counts from the first `tk inactive`. `reset` starts the time again and gives an empty string.
        }
        returns {The milliseconds since the last input, or an empty string for `reset`.}
        difference {Tk 8.6.16 on X11 counts the input of each app of the display, from the screen saver extension, and gives -1 when the display lacks it. ztk counts the input of its own windows.}
        example {tk inactive reset; expr {[tk inactive] >= 0}} 1
        example {tk inactive reset} {}
        error {tk inactive now} {bad option "now": must be reset} {TCL LOOKUP INDEX option now}
        error {tk inactive reset now} {wrong # args: should be "tk inactive ?-displayof window? ?reset?"} {TCL WRONGARGS}
        option -displayof {
            type {window}
            summary {Names the window of the display.}
        }
    }

    subcommand systray {
        tcl 9.1
        synopsis {tk systray create -image IMAGE ?-text TEXT? ?-button1 SCRIPT? ?-button3 SCRIPT?}
        synopsis {tk systray configure ?OPTION? ?VALUE OPTION VALUE ...?}
        synopsis {tk systray exists}
        synopsis {tk systray destroy}
        summary {Makes, changes, and removes the icon of the app in the tray of the system, as Tk 9 does.}
        description {
            With Tcl 9, as in Tk 9. `create` makes the one icon of the app, with a Tk image, a tooltip text, and the scripts of a click of button 1 and button 3. `configure` sets options, or with one OPTION gives its value, or with none gives each option and its value. `exists` gives 1 when the icon exists. `destroy` removes it.

            The arguments and the errors are those of Tk 9.1. The icon is one of `ztk::tray`: in the menu bar of macOS, in the notification area of Windows, and in the panel of a Linux desktop that shows StatusNotifierItem icons, on Wayland and on X11. Where `ztk::has tray` gives 0, and with no session bus on Linux, no icon shows and ztk keeps the options.
        }
        returns {An empty string; `exists` gives 0 or 1, and `configure` with one option or none gives the values.}
        difference {On X11, Tk 9.1 puts the icon in a tray of the XEmbed protocol, and ztk gives it to the panel through the session bus. Tk 8.6.16 has no `tk systray`.}
        example {
            image create photo dot -width 16 -height 16
            tk systray create -image dot -text Ready
            set shown [list [tk systray exists] [tk systray configure -text]]
            tk systray destroy
            set shown
        } {1 Ready}
        error {tk systray create -text Ready} {missing required option "-image"} {TK SYSTRAY CREATE}
        error {tk systray configure} {systray not created} {TK SYSTRAY CREATE}
        option -image {
            type {string}
            summary {Sets the Tk image of the icon.}
        }
        option -text {
            type {string}
            summary {Sets the tooltip text of the icon.}
        }
        option -button1 {
            type {script}
            summary {Sets the script of a click of button 1.}
        }
        option -button3 {
            type {script}
            summary {Sets the script of a click of button 3.}
        }
    }

    subcommand sysnotify {
        tcl 9.1
        synopsis {tk sysnotify TITLE MESSAGE}
        summary {Shows a notification of the system, as Tk 9 does.}
        description {
            With Tcl 9, as in Tk 9. TITLE is the heading of the notification and MESSAGE its text. ztk shows the first 64 characters of TITLE and the first 1024 of MESSAGE, and an empty TITLE gives the name of the app. The command needs the capability `notify`: with no capability or no service for notifications, nothing shows and the command gives no error.
        }
        returns {An empty string.}
        difference {Tk 9.1 needs no capability. Tk 8.6.16 has no `tk sysnotify`.}
        example {tk sysnotify Done {The file is saved.}} {}
        error {tk sysnotify Done} {wrong # args: should be "tk sysnotify title message"} {TCL WRONGARGS}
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
        option -displayof {
            type {window}
            summary {Names the window of the display.}
        }
    }
}
