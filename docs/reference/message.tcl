# The widget reference: message. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command message {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {message PATHNAME ?OPTION VALUE ...?}
    summary {Makes a message: a widget that shows a text of more than one line.}
    description {
        Makes a message widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A message shows a text and breaks it into lines at spaces. With `-width` 0, the ratio of `-aspect` sets the length of the lines. A message runs no script.

        The parent of PATHNAME must exist, and PATHNAME must not. A message is a `Message` in CSS and for the option database, and `ztk::class` gives it a style class for a stylesheet.
    }
    returns {PATHNAME.}
    difference {The fonts and the padding of the theme differ from Tk, so the size of a message and its lines differ from Tk 8.6.16.}
    difference {`-highlightbackground` and `-highlightcolor` are stored with no effect.}
    difference {The theme gives the border, so the default `-borderwidth` is 0. In Tk 8.6.16 it is 1.}
    see {label {message configure}}
    example {
        message .note -text "The file has changes that are not saved. Save them before you close the window?"
        .note cget -aspect
    } 150
    example {winfo class [message .go]} Message
    error {message .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        message .twice
        message .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {message .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {message} {wrong # args: should be "message pathName ?-option value ...?"} {TCL WRONGARGS}
    option -anchor {
        value ANCHOR
        type anchor
        default center
        dbname anchor
        dbclass Anchor
        summary {The place of the content in a message larger than it.}
        description {
            When the message is larger than its text, the anchor puts the text at that side or corner. `center` puts it in the middle.
        }
        values {n ne e se s sw w nw center}
        example {
            message .anchor -anchor w
            .anchor cget -anchor
        } w
        error {message .anchor2 -anchor middle} {bad anchor "middle": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor middle}
    }
    option -aspect {
        look {50 150 400} -with {-text {A note that is long enough to wrap}}
        value PERCENT
        type integer
        default 150
        dbname aspect
        dbclass Aspect
        summary {The ratio of the width to the height of the text, in percent.}
        description {
            With `-width` 0, the message breaks its text into lines so that 100 times the width divided by the height is near this value. 150 makes the text one and a half times as wide as it is tall.
        }
        example {
            message .aspect -text "one two three four five six seven eight"
            message .aspectwide -text "one two three four five six seven eight" -aspect 400
            expr {[winfo reqwidth .aspectwide] > [winfo reqwidth .aspect]}
        } 1 -note {A larger aspect gives a wider message.}
        error {message .aspect2 -aspect x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {message .aspect2 -aspect x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-text Note}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the message.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            message .background -background {#336699}
            .background cget -background
        } {#336699}
        error {message .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        look {0 1 4} -with {-text Note -relief solid}
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the message.}
        description {
            The width of the border around the message. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            message .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {message .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {message .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the message.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            message .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {message .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-text Note}
        value FONT
        type font
        default TkDefaultFont
        dbname font
        dbclass Font
        summary {The font of the text.}
        description {
            A font name, such as `TkDefaultFont`, or a font description, such as `{Helvetica 12 bold}`. A family that does not exist falls back to a font of the system.
        }
        example {
            message .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {message .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {message .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -foreground {
        look {#b91c1c #2563eb} -with {-text Note}
        value COLOR
        type color
        default {#000000}
        dbname foreground
        dbclass Foreground
        summary {The color of the text.}
        description {
            The color of the text. `-fg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            message .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {message .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the message has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the message does not have the focus. ztk stores the value with no effect.
        }
        example {
            message .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {message .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the message has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the message has the focus. ztk stores the value with no effect.
        }
        example {
            message .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {message .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 0
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the message that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            message .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {message .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {message .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -justify {
        look {left center right} -with {-text "Short\nA longer line"}
        value SIDE
        type justification
        default left
        dbname justify
        dbclass Justify
        summary {The alignment of the lines of the text.}
        description {
            How the lines of the text line up with each other: at the left, in the middle, or at the right.
        }
        values {left right center}
        example {
            message .justify -justify right
            .justify cget -justify
        } right
        error {message .justify2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle}
    }
    option -padx {
        look {1 4 16} -with {-text Note}
        value DISTANCE
        type {screen distance}
        default -1
        dbname padX
        dbclass Pad
        summary {The space at the left and the right of the content.}
        description {
            The space between the text and the left and the right sides. The default -1 leaves the padding to the theme, and a value of the script replaces it.
        }
        example {
            message .padx -padx 4
            .padx cget -padx
        } 4
        error {message .padx2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {message .padx2 -padx x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -pady {
        look {1 2 10} -with {-text Note}
        value DISTANCE
        type {screen distance}
        default -1
        dbname padY
        dbclass Pad
        summary {The space above and below the content.}
        description {
            The space between the text and the top and the bottom. The default -1 leaves the padding to the theme, and a value of the script replaces it.
        }
        example {
            message .pady -pady 4
            .pady cget -pady
        } 4
        error {message .pady2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {message .pady2 -pady x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-text Note -borderwidth 4}
        value RELIEF
        type relief
        default flat
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. The theme draws the border, and the CSS of the theme can give a relief its own look with `border-style`.
        }
        values {flat groove raised ridge solid sunken}
        example {
            message .relief -relief groove
            .relief cget -relief
        } groove
        error {message .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -takefocus {
        value TEXT
        type string
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the message.}
        description {
            `1` puts the message in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            message .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -text {
        look {Note {A longer note}}
        value TEXT
        type string
        default {}
        dbname text
        dbclass Text
        summary {The text of the message.}
        description {
            The text that the message shows. The message breaks the text at spaces into lines, and a newline starts a new line.
        }
        example {
            message .text -text Save
            .text cget -text
        } Save
        noerrors {Each string is a valid text.}
    }
    option -textvariable {
        value VAR
        type {variable name}
        default {}
        dbname textVariable
        dbclass Variable
        summary {A global variable whose value is the text of the message.}
        description {
            The message shows the value of the global variable VAR, and changes its text when the variable changes.
        }
        example {
            message .textvariable -textvariable v
            .textvariable cget -textvariable
        } v
        noerrors {Each name is a valid variable name.}
    }
    option -width {
        look {0 60 120} -with {-text {A note that is long enough to wrap}}
        value DISTANCE
        type {screen distance}
        default 0
        dbname width
        dbclass Width
        summary {The length of the lines of the text.}
        description {
            With a value more than 0, the message breaks its text into lines of at most this length, and `-aspect` has no effect. 0 uses `-aspect`.
        }
        example {
            message .width -text "one two three four five six" -width 60
            update
            winfo reqwidth .width
        } 60
        error {message .width2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {message .width2 -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the message.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{message configure}}
        example {
            message .cg -aspect 200
            .cg cget -aspect
        } 200
        error {message .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {message .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the message.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{message cget}}
        example {
            message .cf -aspect 200
            .cf configure -aspect
        } {-aspect aspect Aspect 150 200}
        example {
            message .cf2
            llength [.cf2 configure]
        } 21
        error {message .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {message .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
