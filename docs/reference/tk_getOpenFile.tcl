# The reference of the command tk_getOpenFile. The format is the format
# of ztcl (docs/dev/reference-format.md in the ztcl repository).

command tk_getOpenFile {
    area dialogs
    kind command
    since 1.0.0-beta.1
    synopsis {tk_getOpenFile ?-option VALUE ...?}
    summary {Shows a dialog to choose a file to open, and gives its path.}
    description {
        Shows a modal dialog of files and folders, waits until the user chooses a file or cancels, and gives the path of the file. A cancel gives an empty string. The dialog gives only the path: the script opens the file.

        A dialog gives paths, so it needs the file capability. In the jail of a root folder, the path is from the root.

        The dialog depends on the backend:

        - On Windows and macOS, and on Linux with Wayland, the dialog is the file dialog of the platform. On Wayland it comes from the file chooser portal of the desktop.
        - On iOS, the dialog is the document picker of the system.
        - The other backends show a dialog that ztk draws with its widgets: a list of the folder, a field for the name, and a combobox of the file types.
        - The headless backend has a fake dialog of the platform for the tests. With no answer from the test, it gives an empty string at once, as a cancel. `ztk::inject . dialog PATH` sets the answer of the next dialog. With `ZTK_FILE_DIALOGS=0` in the environment, it shows the dialog that ztk draws, as the test suite of Tk needs.
        - In the web build, an app that runs from a URL has no file dialogs: the command does not exist.

        The dialog that ztk draws has the names of Tk: it is `__tk_filedialog` under the parent, and the array `::tk::dialog::file::__tk_filedialog` has its buttons `okBtn` and `cancelBtn` and its entry `ent`.

        `-message` exists only with a dialog of the platform, and the dialogs of Windows show no message. The message of a bad option lists the options of the dialog of the backend.
    }
    returns {The path of the file, a list of paths with `-multiple 1`, or an empty string after a cancel.}
    difference {On Linux, ztk shows the dialog of the desktop through the portal. Tk 8.6.16 on X11 shows a dialog of its own.}
    difference {The dialog that ztk draws has no `-message` option.}
    difference {Some errors still have the `-errorcode` `NONE`. Tk 8.6.16 gives codes such as `TK LOOKUP OPTION` and `TK VALUE FILE_TYPE`.}
    see {tk_messageBox}
    example {
        tk_getOpenFile -title "Open a script" -filetypes {{Tcl .tcl} {All *}}
    } {} -note {The headless backend answers with a cancel.}
    example {
        ztk::inject . dialog /u/ada/notes.txt
        tk_getOpenFile -title "Open a note"
    } /u/ada/notes.txt -note {The headless backend gives the answer of `ztk::inject`.}
    error {tk_getOpenFile -name a.txt} {bad option "-name": must be -defaultextension, -filetypes, -initialdir, -initialfile, -message, -multiple, -parent, -title, or -typevariable} {TK LOOKUP OPTION -name} -note {The list of the headless backend, which has the options of a dialog of the platform.}
    error {tk_getOpenFile -title} {value for "-title" missing} {TK VALUE_MISSING}
    option -defaultextension {
        value EXTENSION
        type string
        default {}
        summary {The extension of a name with none, for the file dialogs of Tk that save.}
        description {
            An open dialog accepts the option for the scripts of Tk. The dialog of a platform can use it to select a filter.
        }
        example {tk_getOpenFile -defaultextension .txt} {}
        noerrors {Any text is an extension.}
    }
    option -filetypes {
        value LIST
        type list
        default {}
        summary {The filters of the dialog: a list of file types, each a name and its patterns.}
        description {
            Each element is a list of a name and a list of extensions or patterns, such as `{Images {.png .jpg}}`, with an optional third element of Mac file types. An extension `.txt` matches `*.txt`, and `*` matches each file. The dialog shows the files of the first type at the start, and the user can select another type.
        }
        example {tk_getOpenFile -filetypes {{Text {.txt .md}} {All *}}} {}
        error {tk_getOpenFile -filetypes {{Text}}} {bad file type "Text", should be "typeName {extension ?extensions ...?} ?{macType ?macTypes ...?}?"} NONE
    }
    option -initialdir {
        value FOLDER
        type path
        default {}
        summary {The folder that the dialog shows at the start.}
        description {
            In the dialog that ztk draws, an empty value or a folder that does not exist shows the current folder.
        }
        example {tk_getOpenFile -initialdir /nonexistent} {}
        noerrors {A folder that does not exist is not an error.}
    }
    option -initialfile {
        value NAME
        type string
        default {}
        summary {The name of the file that the dialog selects at the start.}
        description {
            The name goes in the field of the name.
        }
        example {tk_getOpenFile -initialfile notes.txt} {}
        noerrors {Any text is a name.}
    }
    option -message {
        value TEXT
        type string
        default {}
        summary {A text that the dialog of the platform shows over the files.}
        description {
            The option exists with a dialog of the platform. The dialogs of Windows show no message, and the dialog that ztk draws has no such option.
        }
        example {tk_getOpenFile -message "Select a script to run."} {}
        noerrors {Any text is a message.}
    }
    option -multiple {
        value BOOLEAN
        type boolean
        default 0
        summary {Lets the user choose more than one file.}
        description {
            With a true value the result is a list of paths, also for one file.
        }
        example {tk_getOpenFile -multiple 1} {}
        error {tk_getOpenFile -multiple some} {expected boolean value but got "some"} {TCL VALUE NUMBER}
    }
    option -parent {
        value WINDOW
        type window
        default .
        summary {The window that the dialog belongs to.}
        description {
            The dialog shows over the toplevel of WINDOW. The window must exist.
        }
        example {tk_getOpenFile -parent .} {}
        error {tk_getOpenFile -parent .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }
    option -title {
        value TEXT
        type string
        summary {The title of the window of the dialog.}
        description {
            The default is `Open`, in the language of msgcat for the dialog that ztk draws.
        }
        example {tk_getOpenFile -title "Open a picture"} {}
        error {tk_getOpenFile -title} {value for "-title" missing} {TK VALUE_MISSING}
    }
    option -typevariable {
        value VARNAME
        type {variable name}
        default {}
        summary {A global variable with the name of the file type of the dialog.}
        description {
            When the variable has the name of a type of `-filetypes`, the dialog shows that type at the start. After the user chooses a file, the variable gets the name of the type that the dialog showed. A cancel leaves the variable as it is.
        }
        example {
            unset -nocomplain ::kind
            tk_getOpenFile -typevariable ::kind -filetypes {{Text .txt} {All *}}
            info exists ::kind
        } 0 -note {The cancel of the headless backend sets no variable.}
        noerrors {Any text is a name of a variable.}
    }
}
