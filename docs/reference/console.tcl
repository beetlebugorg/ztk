# The reference of the command console. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command console {
    area widgets
    kind command
    since 1.0.0-beta.10
    synopsis {console SUBCOMMAND ?ARG?}
    summary {Shows, hides, and names the console window of the app, and runs a script in its interpreter.}
    description {
        The console is a window where the user types Tcl commands for the app and sees the output of `puts`. ztk has the `console` command on each platform, as Tk has it on Windows and macOS, so a script that checks `[info commands console]` finds it and uses it.

        The window is the toplevel `.console`, made at the first `console show` or `console eval` and withdrawn until `console show`. Its screen is a `ztk::terminal` that runs the shell of ztcl in the interpreter of the app: the prompt, the colors, Tab completion, the history with Up and Down, and the help of the shell. In a build with no terminal widget, the screen is a text widget with an entry. The close button of the window hides it.

        From the first `console show` or `console eval`, each `puts` to stdout and stderr also goes to the console, above the prompt; the line that the user is typing stays. The output of stderr is red. The output of a command typed in the console goes to the console only.

        `tk_library` names the folder `//zipfs:/lib/tk`, which has the file `console.tcl` of ztk with these commands. A script can source `[file join $tk_library console.tcl]` again: the file only defines the procs.

        The command `consoleinterp eval SCRIPT` and `consoleinterp record SCRIPT` evaluate SCRIPT at the global level, as the command of the same name in the console interpreter of Tk does in the main interpreter.
    }
    returns {The result of the subcommand.}
    difference {Tk runs the console in a second interpreter with its own windows, and `.console` is its text widget. ztk has one interpreter: `console eval` runs the script in the interpreter of the app, and `.console` is a toplevel. A binding of `.console` runs for the toplevel only, as the binding of the text widget does in Tk. `.console configure -font` and other options of a text widget are errors.}
    difference {`consoleinterp record` adds no entry to the history of `history`, which ztcl does not have.}
    difference {Tk 8.6.16 on X11 has no `console` command.}
    see {{tk appname} {ztk::terminal}}
    example {
        if {[llength [info commands console]]} {
            console title "App Console"
        }
        console title
    } {App Console} -note {The branch of a script for a Tk with a console.}
    error {console} {wrong # args: should be "console option ?arg?"} {TCL WRONGARGS}
    error {console print} {bad option "print": must be eval, hide, show, or title} {TCL LOOKUP INDEX option print}
    error {consoleinterp eval} {wrong # args: should be "consoleinterp eval|record script"} {TCL WRONGARGS}
    error {consoleinterp run {}} {bad option "run": must be eval or record} {TCL LOOKUP INDEX option run}

    subcommand show {
        synopsis {console show}
        summary {Shows the console window.}
        description {
            Makes the window at the first call, maps it, raises it, and gives the focus to its screen.
        }
        returns {An empty string.}
        example {console show; winfo viewable .console} 1
        error {console show now} {wrong # args: should be "console show"} {TCL WRONGARGS}
    }
    subcommand hide {
        synopsis {console hide}
        summary {Withdraws the console window.}
        description {
            With no window yet, does nothing and makes none, so an app can hide the console at its start.
        }
        returns {An empty string.}
        example {console show; console hide; winfo ismapped .console} 0
        example {console hide} {}
        error {console hide now} {wrong # args: should be "console hide"} {TCL WRONGARGS}
    }
    subcommand title {
        synopsis {console title ?TITLE?}
        summary {Gives or sets the title of the console window.}
        description {
            The default is the name of the app and the word Console, such as `editor.tcl Console`. With TITLE, sets the title, also before the window exists.
        }
        returns {The title with no TITLE, or an empty string.}
        example {console title Log; console title} Log
        error {console title a b} {wrong # args: should be "console title ?title?"} {TCL WRONGARGS}
    }
    subcommand eval {
        synopsis {console eval SCRIPT}
        summary {Evaluates SCRIPT at the global level, where the console window exists.}
        description {
            Makes the window if it does not exist, withdrawn, so a script can configure it before `console show`.
        }
        returns {The result of SCRIPT.}
        example {console eval {expr {6 * 7}}} 42
        example {
            set ::shown 0
            console eval {bind .console <Map> {incr ::shown}}
            console show
            update
            set ::shown
        } 1 -note {The binding runs once, for the toplevel.}
        error {console eval} {wrong # args: should be "console eval command"} {TCL WRONGARGS}
    }
}
