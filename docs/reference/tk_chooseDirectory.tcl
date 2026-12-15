# The reference of the command tk_chooseDirectory. The format is the format
# of ztcl (docs/dev/reference-format.md in the ztcl repository).

command tk_chooseDirectory {
    area dialogs
    kind command
    since 1.0.0-beta.1
    synopsis {tk_chooseDirectory ?-option VALUE ...?}
    summary {Shows a dialog to choose a folder, and gives its path.}
    description {
        Shows a modal dialog of folders, waits until the user chooses a folder or cancels, and gives the path of the folder. A cancel gives an empty string.

        A dialog gives paths, so it needs the file capability. In the jail of a root folder, the path is from the root.

        The dialog depends on the backend:

        - On Windows and macOS, and on Linux with Wayland, the dialog is the file dialog of the platform. On Wayland it comes from the file chooser portal of the desktop.
        - On iOS, the dialog is the document picker of iOS for a folder. A folder of the Files app is out of the root folder of the file commands, so the app gets a copy of the folder, with its files and subfolders, in a new folder of `ztk-files` of `tk appdata`, and the command gives the path of the copy. `-initialdir` and `-title` have no effect there.
        - The other backends show a dialog that ztk draws with its widgets: a list of the folder and a field for the name of a folder in it. The field starts with the path of the folder that the dialog shows, and with an empty field OK gives no folder, as in Tk.
        - The headless backend has a fake dialog of the platform for the tests. With no answer from the test, it gives an empty string at once, as a cancel. `ztk::inject . dialog PATH` sets the answer of the next dialog. With `ZTK_FILE_DIALOGS=0` in the environment, it shows the dialog that ztk draws, as the test suite of Tk needs.
        - In the web build, an app that runs from a URL has no file dialogs: the command does not exist.

        The dialog that ztk draws has the names of Tk: it is `__tk_choosedir` under the parent, and the array `::tk::dialog::file::__tk_choosedir` has its buttons `okBtn` and `cancelBtn` and its entry `ent`.

        `-mustexist` exists for the scripts of Tk. A folder that the dialog of a platform gives exists.
    }
    returns {The path of the folder, or an empty string after a cancel.}
    difference {On Linux, ztk shows the dialog of the desktop through the portal. Tk 8.6.16 on X11 shows a dialog of its own.}
    difference {On iOS, the command gives the path of a copy of the folder. Tk has no iOS port.}
    difference {Some errors still have the `-errorcode` `NONE`. Tk 8.6.16 gives codes such as `TK LOOKUP OPTION` and `TK LOOKUP WINDOW`.}
    see {tk_getOpenFile tk_getSaveFile}
    example {
        tk_chooseDirectory -title "Choose the folder of the project"
    } {} -note {The headless backend answers with a cancel.}
    error {tk_chooseDirectory -name a.txt} {bad option "-name": must be -initialdir, -mustexist, -parent, or -title} {TK LOOKUP OPTION -name}
    error {tk_chooseDirectory -title} {value for "-title" missing} {TK VALUE_MISSING}
    option -initialdir {
        value FOLDER
        type path
        default {}
        summary {The folder that the dialog shows at the start.}
        description {
            In the dialog that ztk draws, an empty value or a folder that does not exist shows the current folder.
        }
        example {tk_chooseDirectory -initialdir /nonexistent} {}
        noerrors {A folder that does not exist is not an error.}
    }
    option -mustexist {
        value BOOLEAN
        type boolean
        default 0
        summary {Gives only a folder that exists.}
        description {
            With a true value, the dialog that ztk draws does not accept the name of a folder that does not exist. With a false value, the user can type the name of a new folder, and the script makes it.
        }
        example {tk_chooseDirectory -mustexist 1} {}
        error {tk_chooseDirectory -mustexist maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -parent {
        value WINDOW
        type window
        default .
        summary {The window that the dialog belongs to.}
        description {
            The dialog shows over the toplevel of WINDOW. The window must exist.
        }
        example {tk_chooseDirectory -parent .} {}
        error {tk_chooseDirectory -parent .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
    }
    option -title {
        value TEXT
        type string
        summary {The title of the window of the dialog.}
        description {
            The default is `Choose Directory`, in the language of msgcat for the dialog that ztk draws.
        }
        example {tk_chooseDirectory -title "Choose a folder"} {}
        error {tk_chooseDirectory -title} {value for "-title" missing} {TK VALUE_MISSING}
    }
}
