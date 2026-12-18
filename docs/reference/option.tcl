# The reference of the command option. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command option {
    area styles
    kind command
    since 1.0.0-beta.1
    synopsis {option SUBCOMMAND ?ARG ...?}
    summary {Adds, reads, and clears the entries of the option database, which gives the default options of new widgets.}
    description {
        The option database is a list of entries. Each entry has a pattern, a value, and a priority. A new widget looks up each option that the script does not give, by the database name and the database class of the option, such as `background` and `Background`. A value of the database replaces the default of the widget and the value of the theme. A widget that exists keeps its options.

        A pattern is a list of words with `.` or `*` before each word. A word is a widget name, such as `ok`, or a class, such as `Button`. The last word is the name or the class of the option. A `.` matches one level of the widget tree, and a `*` matches any count of levels. So `*Button.background` matches the background of each button, and `*Frame*Label.foreground` matches the foreground of each label inside a frame.

        When two entries match, the entry with the higher priority wins. With the same priority, the entry that came last wins, also when the other pattern names the widget more closely. The first word of a pattern can be the name of the app, as `winfo name .` and `tk appname` give it.

        A subcommand can have a short form, such as `option a` for `option add`.

        The page of each widget gives the database name and class of each option, such as [`button`](cmd:button).
    }
    difference {Some errors still have the `-errorcode` `NONE`, except a wrong count of arguments. Tk 8.6.16 gives codes such as `TCL LOOKUP INDEX option` and `TK VALUE PRIORITY`.}
    see {{option add} {option get} button label}
    example {
        option add *Button.foreground red
        button .b
        .b cget -foreground
    } red
    example {
        option add *Frame*Label.foreground blue
        frame .f
        label .f.l
        .f.l cget -foreground
    } blue
    error {option} {wrong # args: should be "option cmd arg ?arg ...?"} {TCL WRONGARGS}
    error {option set *x 1} {bad option "set": must be add, clear, get, or readfile} {TCL LOOKUP INDEX option set}

    subcommand add {
        synopsis {option add PATTERN VALUE ?PRIORITY?}
        summary {Adds an entry to the option database.}
        description {
            Adds the entry of PATTERN with VALUE. The new widgets after the call get the value. PRIORITY is a number from 0 to 100, or one of the words of the table below. The default is `interactive`.
        }
        returns {An empty string.}
        see {{option get} {option clear}}
        argument PATTERN {
            type pattern
            summary {The words of the widget tree and the option, each after a `.` or a `*`.}
        }
        argument VALUE {
            type string
            summary {The value of the option for each widget that matches.}
        }
        argument PRIORITY {
            type priority
            default interactive
            optional
            summary {The priority of the entry: a number from 0 to 100, or a word.}
            choice widgetDefault {The priority 20, for the defaults of a set of widgets.}
            choice startupFile {The priority 40, for the file of an app.}
            choice userDefault {The priority 60, for the settings of the user.}
            choice interactive {The priority 80, the default.}
        }
        example {
            option add *Label.text first 30
            option add *Label.text second 20
            label .l
            .l cget -text
        } first -note {The entry with the higher priority wins, also when it came first.}
        example {
            option clear
            label .early
            option add *Label.text late
            .early cget -text
        } {} -note {A widget that exists keeps its options.}
        error {option add *x 1 101} {bad priority level "101": must be widgetDefault, startupFile, userDefault, interactive, or a number between 0 and 100} NONE
        error {option add *x 1 high} {bad priority level "high": must be widgetDefault, startupFile, userDefault, interactive, or a number between 0 and 100} NONE
        error {option add *x} {wrong # args: should be "option add pattern value ?priority?"} {TCL WRONGARGS}
    }

    subcommand get {
        synopsis {option get WINDOW NAME CLASS}
        summary {Gives the value of the option database for an option of a window.}
        description {
            Looks up the option with the database name NAME and the database class CLASS for WINDOW, with the rules of the patterns and the priorities. The result is an empty string when no entry matches.
        }
        returns {The value of the best entry, or an empty string.}
        see {{option add}}
        example {
            option add *Button.background yellow
            button .g
            option get .g background Background
        } yellow
        example {
            button .g2
            option get .g2 cursor Cursor
        } {}
        error {option get .nope a A} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        error {option get .} {wrong # args: should be "option get window name class"} {TCL WRONGARGS}
    }

    subcommand clear {
        synopsis {option clear}
        summary {Removes each entry of the option database.}
        description {
            The new widgets after the call get the defaults of the widget and the theme. A widget that exists keeps its options.
        }
        returns {An empty string.}
        see {{option add}}
        example {
            option add *Button.text Hello
            option clear
            button .c
            .c cget -text
        } {}
        error {option clear all} {wrong # args: should be "option clear "} {TCL WRONGARGS}
    }

    subcommand readfile {
        synopsis {option readfile FILENAME ?PRIORITY?}
        summary {Adds the entries of a file to the option database.}
        description {
            The file is UTF-8. Each line of the file is an entry: a pattern, a colon, and a value. The spaces after the colon are not part of the value. A line that ends with a backslash goes on in the next line. A line that starts with `!` or `#` is a comment, and an empty line is skipped. Each entry gets PRIORITY, `interactive` by default.

            In a value, `\\` is a backslash, `\n` a newline, and a backslash with three octal digits the character of that code, such as `\101` for `A`. A value that starts with `\ ` (a backslash and a space) starts with a space. Another backslash stays in the value.

            The file opens through the file commands of the script, so it needs the file capability, and in the jail of a root folder the path is from the root.
        }
        returns {An empty string.}
        see {{option add}}
        argument FILENAME {
            type path
            summary {The path of the file of entries.}
        }
        argument PRIORITY {
            type priority
            default interactive
            optional
            summary {The priority of each entry, as for `option add`.}
        }
        example {
            set f [file tempfile path]
            puts $f "! The colors of the app\n*Button.foreground: green"
            close $f
            option readfile $path
            file delete $path
            button .r
            .r cget -foreground
        } green
        error {
            set f [file tempfile path]
            puts $f "no colon here"
            close $f
            option readfile $path
        } {missing colon on line 1} {TK OPTIONDB COLON}
        error {option readfile /nonexistent/app.txt} {couldn't open "/nonexistent/app.txt": no such file or directory} {POSIX ENOENT {no such file or directory}}
    }
}
