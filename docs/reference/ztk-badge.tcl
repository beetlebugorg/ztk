# The reference of the widget ztk::badge. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::badge {
    area widgets
    kind widget
    since 1.0.0-beta.14
    synopsis {ztk::badge PATHNAME ?OPTION VALUE ...?}
    summary {Makes a badge: a short label in a pill that states a fact, such as "New" or "Restart to apply".}
    description {
        Makes a badge with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The badge shows its `-text`, or the value of its `-textvariable`, as a label does.

        A badge has no action. Its size is its text and the padding of its style, on one line. Keep the text to 3 words or less. The class of the widget is `Badge`. The modern theme draws a pill with a 1 px border. The classic theme draws a box in the colors of `wish`.

        The tone is a style class: a sheet selects `Badge.warning` and gives the tone its own colors. A sheet styles a badge by its class and tone:

        ```css
        Badge { border-radius: 999px; padding: 1px 8px; font-weight: 600; }
        Badge.warning { background-color: var(--warning); }
        ```

        The badge is a kind of the native API, in each language:

        | Language | Name |
        |---|---|
        | Zig | `ztk.Badge`, with the options struct of the kind |
        | C | `ztk_badge_options` and the `ztk_badge_*` functions of `ztk/badge.h` |
        | Go | `BadgeOptions` and the methods of `Badge` |
        | Rust | `ztk::widgets::Badge` and `BadgeOptions` |

        [`ztk::class`](commands/class/) gives a badge another style class, and [`ztk::style`](commands/style/) changes a style.

        All platforms have it: Windows, macOS, Linux, the web, iOS, Android, and headless.
    }
    returns {The path name of the badge.}
    see {label}
    example {
        ztk::badge .new -text New -tone accent
        ztk::badge .restart -text "Restart to apply" -tone warning
        pack .new .restart -side left -padx 6 -pady 12
        list [.new cget -tone] [.restart cget -text]
    } {accent {Restart to apply}}
    example {winfo class [ztk::badge .cls -text Beta]} Badge
    error {ztk::badge} {wrong # args: should be "ztk::badge pathName ?-option value ...?"} {TCL WRONGARGS}
    error {ztk::badge .bad -tone loud} {bad tone "loud": must be neutral, accent, warning, or danger} {TCL LOOKUP INDEX tone loud}
    error {ztk::badge .bad2 -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    option -background {
        value COLOR
        type color
        default {from the style}
        dbname background
        dbclass Background
        summary {The fill of the badge.}
        description {
            The fill of the badge. With no value, the style of the tone gives the fill. The short form is `-bg`.
        }
        example {
            ztk::badge .bg -text Beta -background #ffeeaa
            .bg cget -background
        } {#ffeeaa}
        error {ztk::badge .bg2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -cursor {
        value CURSOR
        type cursor
        default {}
        dbname cursor
        dbclass Cursor
        summary {The cursor over the badge.}
        description {
            The name of the cursor that shows while the pointer is over the badge. An empty value uses the cursor of the parent.
        }
        example {
            ztk::badge .cu -text Beta -cursor hand2
            .cu cget -cursor
        } hand2
        noerrors {An option with a value that is not a cursor name is stored as given, as for each other widget of ztk.}
    }
    option -font {
        value FONT
        type font
        default TkDefaultFont
        dbname font
        dbclass Font
        summary {The font of the text.}
        description {
            The font of the text. A sheet can change it, such as with `font-weight: 600` for the class `Badge`.
        }
        example {
            ztk::badge .ft -text Beta -font TkHeadingFont
            .ft cget -font
        } TkHeadingFont
        noerrors {The widget stores the font name as given and resolves it when it draws.}
    }
    option -foreground {
        value COLOR
        type color
        default {from the style}
        dbname foreground
        dbclass Foreground
        summary {The color of the text.}
        description {
            The color of the text. With no value, the style of the tone gives it. The short form is `-fg`.
        }
        example {
            ztk::badge .fg -text Beta -foreground #aa0000
            .fg cget -foreground
        } {#aa0000}
        error {ztk::badge .fg2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -takefocus {
        value BOOLEAN
        type string
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key moves the focus to the badge.}
        description {
            A badge takes no focus, so the default is 0.
        }
        example {
            ztk::badge .tf -text Beta
            .tf cget -takefocus
        } 0
        noerrors {The option stores each value as given, as in Tk.}
    }
    option -text {
        value TEXT
        type string
        default {}
        dbname text
        dbclass Text
        summary {The text of the badge.}
        description {
            The text of the badge. Keep it to 3 words or less. With `-textvariable`, the variable gives the text.
        }
        example {
            ztk::badge .tx -text New
            .tx cget -text
        } New
        noerrors {Each string is a valid text.}
    }
    option -textvariable {
        value VARNAME
        type variable
        default {}
        dbname textVariable
        dbclass Variable
        summary {The global variable that holds the text.}
        description {
            The name of a global variable that holds the text, as for a label. A write to the variable changes the badge.
        }
        example {
            set ::state Ready
            ztk::badge .tv -textvariable state
            .tv cget -textvariable
        } state
        noerrors {Each string is a valid variable name.}
    }
    option -tone {
        look {neutral accent warning danger} -with {-text Tone}
        value TONE
        type string
        default neutral
        dbname tone
        dbclass Tone
        values {neutral accent warning danger}
        choice neutral {The colors of the style of the badge.}
        choice accent {The accent color of the theme, for news and for what is new.}
        choice warning {A color of caution, for a state that needs a look.}
        choice danger {A color of an error or of a loss.}
        summary {The colors of the badge.}
        description {
            The tone is a style class: a sheet selects `Badge.warning`. Another value is an error.
        }
        example {
            ztk::badge .tn -text Slow -tone warning
            .tn cget -tone
        } warning
        error {ztk::badge .tn2 -tone loud} {bad tone "loud": must be neutral, accent, warning, or danger} {TCL LOOKUP INDEX tone loud}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the badge.}
        description {
            Gives the value of OPTION, with its full name. A short form such as `-fg` works.
        }
        returns {The value of the option.}
        see {{ztk::badge configure}}
        example {
            ztk::badge .cg -text New
            .cg cget -text
        } New
        error {ztk::badge .cg2; .cg2 cget -tex} {unknown option "-tex"} {TK LOOKUP OPTION -tex}
    }
    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the badge.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry. With pairs of options and values, sets each option in order and gives an empty string.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{ztk::badge cget}}
        example {
            ztk::badge .cf -text New
            .cf configure -tone danger
            .cf cget -tone
        } danger
        error {ztk::badge .cf2; .cf2 configure -tone loud} {bad tone "loud": must be neutral, accent, warning, or danger} {TCL LOOKUP INDEX tone loud}
    }
}
