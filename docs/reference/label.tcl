# The widget reference: label. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command label {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {label PATHNAME ?OPTION VALUE ...?}
    summary {Makes a label: a widget that shows a text, an image, or both, and runs no script.}
    description {
        Makes a label widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The label shows its `-text`, the value of its `-textvariable`, or its `-image`. It runs no command on a click: a script can bind one with `bind`.

        The parent of PATHNAME must exist, and PATHNAME must not. A label is a `Label` in CSS and for the option database, and `ztk::class` gives it a style class for a stylesheet.

        The theme draws the border and the padding, so `-borderwidth`, `-padx`, and `-pady` default to 0, and a value of the script overrides the theme. Some options for the look of Tk on X11 are stored with no effect in the modern theme, such as `-highlightthickness` and `-highlightcolor`. [Differences from Tk](differences/) lists them, and the theme `classic` has the look of Tk on X11.

        An option needs its full name or a short form of its own, such as `-bg` for `-background`: `-tex` is an unknown option, in ztk and in Tk 8.6.16.
    }
    returns {PATHNAME.}
    difference {The size in a `-font` description can have a fraction, such as `{Helvetica 12.5}`. Tk 8.6.16 needs an integer.}
    see {button {label configure}}
    example {
        label .name -text Name
        .name cget -text
    } Name
    example {winfo class [label .go -text Go]} Label
    error {label .nocmd -text Hi -command x} {unknown option "-command"} {TK LOOKUP OPTION -command} -note {A label has no command.}
    error {label .x -text a -foo b} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        label .twice
        label .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {label .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {label} {wrong # args: should be "label pathName ?-option value ...?"} {TCL WRONGARGS}
    option -activebackground {
        value COLOR
        type color
        default {#ececec}
        dbname activeBackground
        dbclass Foreground
        summary {The background color of the active state, in the look of Tk on X11.}
        description {
            The background of the label while `-state` is `active`. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. The modern theme shows it in place of the color of the theme, and over a `-background` of the script, as Tk does. A value equal to the default draws no ring, unless the script also sets `-highlightbackground` or `-highlightcolor` to a color other than the default.
        }
        example {
            label .ab -activebackground #ff0000
            .ab cget -activebackground
        } {#ff0000}
        error {label .ab2 -activebackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -activeforeground {
        value COLOR
        type color
        default {#000000}
        dbname activeForeground
        dbclass Background
        summary {The text color of the active state, in the look of Tk on X11.}
        description {
            The color of the text while `-state` is `active`. The class in the option database is `Background`, as in Tk.
        }
        example {
            label .af -activeforeground white
            .af cget -activeforeground
        } white
        error {label .af2 -activeforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -anchor {
        look {w center e} -with {-text Name -width 14}
        value ANCHOR
        type anchor
        default center
        dbname anchor
        dbclass Anchor
        summary {The place of the text or the image in a label larger than it.}
        description {
            When the label is larger than its text or image, such as with `-width` or a geometry manager that stretches it, the anchor puts the content at that side or corner. `center` puts it in the middle.
        }
        values {n ne e se s sw w nw center}
        example {
            label .an -text Go -anchor w
            .an cget -anchor
        } w
        error {label .an2 -anchor middle} {bad anchor "middle": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor middle}
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-text Name}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the label.}
        description {
            The color behind the text. `-bg` is the same option. With no value from the script, `cget` gives the color of the theme, which can differ from the default of the option database: `.b configure -background` lists both. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            label .bg -bg red
            .bg cget -background
        } red
        example {
            label .bg3
            lindex [.bg3 configure -background] 3
        } {#d9d9d9} -note {The default of the option database.}
        error {label .bg2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -bitmap {
        value BITMAP
        type {bitmap name}
        default {}
        dbname bitmap
        dbclass Bitmap
        summary {A bitmap name of Tk to show in place of the text.}
        description {
            The name of a built-in bitmap of Tk: `error`, `gray12`, `gray25`, `gray50`, `gray75`, `hourglass`, `info`, `questhead`, `question`, or `warning`. A value that starts with `@` names a file. ztk stores the value for `cget` and shows no bitmap.
        }
        error {label .bm2 -bitmap nobitmap} {bitmap "nobitmap" not defined} {TK LOOKUP BITMAP nobitmap}
        example {
            label .bm -bitmap error
            .bm cget -bitmap
        } error
    }
    option -borderwidth {
        look {0 1 4} -with {-text Name -relief solid}
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border, in place of the border of the theme.}
        description {
            The width of the border around the label. `-bd` is the same option. The default 0 leaves the border to the theme, and a value of the script replaces it. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            label .bw -text Save
            label .bw6 -text Save -borderwidth 6
            expr {[winfo reqwidth .bw6] > [winfo reqwidth .bw]}
        } 1
        example {
            label .bd -bd 3
            .bd cget -borderwidth
        } 3
        error {label .bw2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {label .bw2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -compound {
        look {none center top bottom left right} -with {-text Name -image ::ref::icon}
        value PLACE
        type compound
        default none
        dbname compound
        dbclass Compound
        summary {Shows the image and the text together, with the image at that side.}
        description {
            With `none`, a label with an `-image` shows only the image. Each other value shows the image and the text, with the image at that side of the text, or under the text with `center`.
        }
        values {none bottom center left right top}
        example {
            image create photo pic -width 40 -height 20
            label .ci -image pic -text Save
            label .cl -image pic -text Save -compound left
            expr {[winfo reqwidth .cl] > [winfo reqwidth .ci]}
        } 1
        error {label .co -compound sideways} {bad compound "sideways": must be bottom, center, left, none, right, or top} {TCL LOOKUP INDEX compound sideways}
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the label.}
        description {
            A cursor name of Tk, such as `hand2`, as the first word of a list. The names are the names of the cursor font of X and the names of Tk on Windows, such as `size_we`, in any case. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        error {label .cu2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
        example {
            label .cu -cursor hand2
            .cu cget -cursor
        } hand2
    }
    option -disabledforeground {
        look {#888888 #b91c1c} -with {-text Name -state disabled}
        value COLOR
        type color
        default {#a3a3a3}
        dbname disabledForeground
        dbclass DisabledForeground
        summary {The text color while the state is disabled.}
        description {The color of the text while `-state` is `disabled`.}
        example {
            label .df -disabledforeground gray50
            .df cget -disabledforeground
        } gray50
        error {label .df2 -disabledforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-text Name}
        value FONT
        type font
        default TkDefaultFont
        dbname font
        dbclass Font
        summary {The font of the text.}
        description {
            A font name, such as `TkDefaultFont`, or a font description, such as `{Helvetica 12 bold}` or `{-family Helvetica -size 12}`. A larger font makes a larger label. A family that does not exist falls back to a font of the system.
        }
        error {label .fo4 -font {Helvetica 12 weird}} {unknown font style "weird"} {TK LOOKUP FONT_STYLE weird}
        error {label .fo5 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {label .fo5 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
        error {label .fo6 -font {-family Helvetica -weight heavy}} {bad -weight value "heavy": must be normal, or bold} {TK LOOKUP -weight heavy}
        error {label .fo7 -font {}} {font "" doesn't exist} {TK LOOKUP FONT {}} -tcl 8.6
        error {label .fo7 -font {}} {font "" does not exist} {TK LOOKUP FONT {}} -tcl 9.1
        example {
            label .fo -text Save
            label .fo2 -text Save -font {Helvetica 24}
            expr {[winfo reqheight .fo2] > [winfo reqheight .fo]}
        } 1
        example {
            label .fo3 -font {Helvetica 12 bold}
            .fo3 cget -font
        } {Helvetica 12 bold}
    }
    option -foreground {
        look {#b91c1c #2563eb} -with {-text Name}
        value COLOR
        type color
        default {#000000}
        dbname foreground
        dbclass Foreground
        summary {The color of the text.}
        description {The color of the text and of a bitmap. `-fg` is the same option.}
        example {
            label .fg -fg #123456
            .fg cget -foreground
        } {#123456}
        error {label .fg2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -height {
        look {0 2 3} -with {-text Name}
        value LINES
        type integer
        default 0
        dbname height
        dbclass Height
        summary {The height of the label in lines of text, or in pixels for an image.}
        description {
            For a label with text, the height in lines of the font. For a label with an image, the height in pixels. 0 makes the label as tall as its content.
        }
        example {
            label .he -text Save
            label .he3 -text Save -height 3
            expr {[winfo reqheight .he3] > 2 * [winfo reqheight .he]}
        } 1
        error {label .he2 -height x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {label .he2 -height x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the label has no focus, in the look of Tk on X11.}
        description {The color of the highlight ring of `-highlightthickness` while the label does not have the focus.}
        example {
            label .hb -highlightbackground white
            .hb cget -highlightbackground
        } white
        error {label .hb2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the label has the focus, in the look of Tk on X11.}
        description {The color of the highlight ring of `-highlightthickness` while the label has the focus.}
        example {
            label .hc -highlightcolor blue
            .hc cget -highlightcolor
        } blue
        error {label .hc2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 0
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the label that shows the focus. The modern theme draws the focus of the default with the stylesheet. A value that the script sets, other than the default, draws a ring of that width outside the box, in `-highlightcolor` with the focus and in `-highlightbackground` without it, and adds the ring to the size, as Tk does.
        }
        example {
            label .ht -text Save
            label .ht5 -text Save -highlightthickness 5
            expr {[winfo reqwidth .ht5] > [winfo reqwidth .ht]}
        } 1
        error {label .ht2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {label .ht2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -image {
        look {{} ::ref::icon} -with {-text Name -compound left} -note {`::ref::icon` is a photo image of 16 by 16 pixels.}
        value IMAGE
        type {image name}
        default {}
        dbname image
        dbclass Image
        summary {An image to show in place of the text.}
        description {
            The name of an image of `image create`. With an image and `-compound none`, the label shows the image and no text. The image must exist when the option is set.
        }
        example {
            image create photo icon -width 40 -height 20
            label .im -image icon -text Save
            label .im2 -image icon
            expr {[winfo reqwidth .im] == [winfo reqwidth .im2]}
        } 1 -note {The text does not show, so the two labels have the same width.}
        error {label .im3 -image noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {label .im3 -image noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -justify {
        look {left center right} -with {-text "Short\nA longer line"}
        value SIDE
        type justification
        default center
        dbname justify
        dbclass Justify
        summary {The alignment of the lines of a text of more than one line.}
        description {
            How the lines of a text with more than one line line up with each other. A text breaks into lines at each newline and at `-wraplength`.
        }
        values {left center right}
        example {
            label .ju -text "one\ntwo" -justify left
            .ju cget -justify
        } left
        error {label .ju2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle}
    }
    option -padx {
        look {1 4 16} -with {-text Name}
        value DISTANCE
        type {screen distance}
        default 0
        dbname padX
        dbclass Pad
        summary {The space at the left and the right of the content, in place of the padding of the theme.}
        description {
            The default 0 leaves the padding to the theme, and a value of the script replaces the padding of the theme at both sides.
        }
        example {
            label .px -text Save
            label .px20 -text Save -padx 20
            expr {[winfo reqwidth .px20] > [winfo reqwidth .px]}
        } 1
        error {label .px2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {label .px2 -padx x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -pady {
        look {1 2 10} -with {-text Name}
        value DISTANCE
        type {screen distance}
        default 0
        dbname padY
        dbclass Pad
        summary {The space above and below the content, in place of the padding of the theme.}
        description {
            The default 0 leaves the padding to the theme, and a value of the script replaces the padding of the theme above and below.
        }
        example {
            label .py -text Save
            label .py10 -text Save -pady 10
            expr {[winfo reqheight .py10] > [winfo reqheight .py]}
        } 1
        error {label .py2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {label .py2 -pady x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-text Name -borderwidth 4}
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
            label .re -text Go -relief groove
            .re cget -relief
        } groove
        error {label .re2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -spans {
        value LIST
        type {span list}
        default {}
        dbname spans
        dbclass Spans
        summary {Parts of the text in the look of a CSS part, as the matched letters of a search.}
        description {
            LIST has groups of three words: START, END, and PART. The characters from index START up to END, not including END, take the color, the background, and the `text-decoration` of the CSS part PART of the label, as `Label::PART` or `.myclass::PART` in `ztk::style add`. LIST is a Tcl list. The indexes count code points from 0 across the lines, as `-underline` counts, and follow a wrap of `-wraplength`. A span starts and ends at the edges of whole grapheme clusters, and a span in text from right to left covers the places of its characters. The spans stay when the text changes. A span with an end at or before its start draws nothing, a span past the end of the text is cut at the end, a span stops before the ellipsis of `text-overflow: ellipsis`, and spans past the first 64 draw nothing. A part with no rule draws in the style of the label. A font in the rule has no effect, so the size of the label stays the same. A later span draws over an earlier one where they overlap. A line with a tab draws no span, and neither does a label with a `-textangle`. A disabled label keeps the colors of its spans: a rule as `Label::hit:disabled` gives them another look. Tk lacks this option: ztk adds it.
        }
        example {
            ztk::style add {Label::hit {color: #b91c1c; background: #fef08a}}
            label .sp -text "Find the match" -spans {9 14 hit}
            .sp cget -spans
        } {9 14 hit}
        error {label .sp2 -spans {0 4}} {bad span list "0 4": must be start end part ?start end part ...?} {TK VALUE SPANS}
    }
    option -state {
        look {normal disabled} -with {-text Name}
        value STATE
        type state
        default normal
        dbname state
        dbclass State
        summary {The look of the label: normal, active, or disabled.}
        description {
            The state changes only the colors of the label: `active` uses `-activebackground` and `-activeforeground`, and `disabled` uses `-disabledforeground` for the text. A label runs no command in any state.
        }
        choice normal {The colors of `-background` and `-foreground`.}
        choice active {The colors of `-activebackground` and `-activeforeground`.}
        choice disabled {The text color of `-disabledforeground`.}
        example {
            label .st -text Off -state disabled
            .st cget -state
        } disabled
        error {label .st2 -state busy} {bad state "busy": must be active, disabled, or normal} {TCL LOOKUP INDEX state busy}
    }
    option -takefocus {
        value VALUE
        type {boolean, empty, or script}
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the label.}
        description {
            `1` puts the label in the order of the Tab key, and `0`, the default of a label, leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            label .tf -takefocus 1
            .tf cget -takefocus
        } 1
    }
    option -text {
        look {Name {Name and more}}
        value TEXT
        type string
        default {}
        dbname text
        dbclass Text
        summary {The text of the label.}
        description {
            The text that the label shows. A newline starts a new line. A longer text makes a wider label, unless `-width` sets the width. With `-textvariable`, the variable sets the text.
        }
        noerrors {Each string is a valid text.}
        example {
            label .tx -text Save
            set w [winfo reqwidth .tx]
            .tx configure -text "Save as"
            expr {[winfo reqwidth .tx] > $w}
        } 1
    }
    option -textangle {
        value DEGREES
        type double
        default 0.0
        dbname textAngle
        dbclass Angle
        summary {The angle of the text in degrees.}
        description {
            The text turns counterclockwise by this angle about its center, and the requested size grows to hold the turned text. The angle counts modulo 360, so `-1` draws as `359`, and `cget` gives the value as it was set. A label with an image does not turn. Tk 9.1 has this option, and ztk has it in each release.
        }
        example {
            label .ta -text "Up the side" -textangle 90
            expr {[winfo reqheight .ta] > [winfo reqwidth .ta]}
        } 1
        error {label .ta2 -textangle x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -textvariable {
        value VAR
        type {variable name}
        default {}
        dbname textVariable
        dbclass Variable
        summary {A global variable whose value is the text of the label.}
        description {
            The label shows the value of the global variable VAR, and changes its text when the variable changes. When VAR has no value, the label sets it to its `-text`. The variable stays after the label is destroyed.
        }
        noerrors {Each name is a valid variable name.}
        example {
            label .tv -textvariable label
            set label Open
            .tv cget -text
        } Open
        example {
            label .tv2 -textvariable start -text Start
            set start
        } Start
    }
    option -underline {
        value INDEX
        type integer
        default -1
        dbname underline
        dbclass Underline
        summary {The index of a character of the text to underline, for a keyboard shortcut.}
        description {
            The index from 0 of the character of `-text` to underline. -1 underlines no character. The underline is a hint for a shortcut key, and the script binds the key itself.
        }
        example {
            label .un -text Save -underline 0
            .un cget -underline
        } 0
        error {label .un2 -underline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {label .un2 -underline x} {bad index "x": must be integer?[+-]integer?, end?[+-]integer?, or ""} NONE -tcl 9.1
    }
    option -width {
        look {0 8 14} -with {-text Name}
        value CHARS
        type integer
        default 0
        dbname width
        dbclass Width
        summary {The width of the label in characters of the font, or in pixels for an image.}
        description {
            For a label with text, the width in average characters of the font. For a label with an image, the width in pixels. 0 makes the label as wide as its content.
        }
        example {
            label .wi -text Hi
            label .wi10 -text Hi -width 10
            expr {[winfo reqwidth .wi10] > [winfo reqwidth .wi]}
        } 1
        error {label .wi2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {label .wi2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -wraplength {
        look {0 60} -with {-text {A text that is long enough to wrap}}
        value DISTANCE
        type {screen distance}
        default 0
        dbname wrapLength
        dbclass WrapLength
        summary {The longest line of the text before it breaks into a new line.}
        description {
            A text longer than this distance breaks at a space into more lines. A word that is wider than the distance breaks after a hyphen of it, or at a zero-width space (U+200B), and else at a letter. 0 breaks no line, so the text is one line long unless it has newlines.
        }
        example {
            label .wr -text "one two three four five six"
            label .wr60 -text "one two three four five six" -wraplength 60
            expr {[winfo reqheight .wr60] > [winfo reqheight .wr] && [winfo reqwidth .wr60] < [winfo reqwidth .wr]}
        } 1
        error {label .wr2 -wraplength x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {label .wr2 -wraplength x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the label.}
        description {
            Gives the value of OPTION, with its full name. With no value from the script, the value is the value of the theme or the default of the option database. A short form such as `-bg` works.
        }
        returns {The value of the option.}
        see {{label configure}}
        example {
            label .cg -text Save
            .cg cget -text
        } Save
        example {
            label .cg2 -fg red
            .cg2 cget -fg
        } red
        error {label .cg3; .cg3 cget -tex} {unknown option "-tex"} {TK LOOKUP OPTION -tex}
        error {label .cg4; .cg4 cget} {wrong # args: should be ".cg4 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the label.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{label cget}}
        example {
            label .cf -text Save
            .cf configure -text
        } {-text text Text {} Save}
        example {
            label .cf2
            .cf2 configure -text Open -width 10
            list [.cf2 cget -text] [.cf2 cget -width]
        } {Open 10}
        example {
            label .cf3
            llength [.cf3 configure]
        } 30 -tcl 8.6
        example {
            label .cf3
            llength [.cf3 configure]
        } 31 -tcl 9.1
        error {label .cf4; .cf4 configure -text a -width} {value for "-width" missing} {TK VALUE_MISSING}
        error {label .cf5; .cf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
