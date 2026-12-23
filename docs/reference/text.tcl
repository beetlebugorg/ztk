# The widget reference: text. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command text {
    area text
    kind widget
    since 1.0.0-beta.1
    synopsis {text PATHNAME ?OPTION VALUE ...?}
    summary {Makes a text: a widget that shows and edits text of many lines, with tags, marks, images, and widgets.}
    description {
        Makes a text widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The content is lines of characters. Tags give ranges of the content a look and bindings, marks keep places that move with the edits, and `image create` and `window create` put images and widgets into the lines.

        Many widget commands take an index of a place in the content. An index is a base with optional changes after it. The base is one of these forms:

        - `LINE.CHAR`: line LINE from 1, and character CHAR from 0. `LINE.end` is the end of the line.
        - `end`: the place after the last character. The content always ends with a newline.
        - A mark, such as `insert` or `current`.
        - `TAG.first` and `TAG.last`: the first character of TAG and the place after its last character.
        - `@X,Y`: the character at the pixel X,Y.
        - The name of an image or a widget in the content.

        A change is `+ N chars`, `- N chars`, `+ N lines`, `- N lines`, `linestart`, `lineend`, `wordstart`, or `wordend`, such as `{1.0 lineend}` or `{end - 1 chars}`. The units `indices`, `displaychars`, `displayindices`, and `displaylines` count places in other ways, and `graphemes` is an addition of ztk.

        The tag `sel` is the selection, the mark `insert` is the insertion cursor, and the mark `current` follows the pointer. The parent of PATHNAME must exist, and PATHNAME must not. A text is a `Text` in CSS and for the option database.
    }
    returns {PATHNAME.}
    difference {`-blockcursor`, `-insertunfocussed`, `-insertborderwidth`, `-setgrid`, `-tabstyle`, `-highlightbackground`, and `-highlightcolor` are stored with no effect.}
    difference {A double click selects a word of UAX #29, such as `3.14`, and a drag after it goes by these words. Tk 8.6.16 ends a word at the point.}
    difference {`-spellcheck`, `-spelllanguage`, and `-autocorrect` are additions of ztk. Tk 8.6.16 has no such options.}
    difference {The text moves, deletes, and wraps by grapheme cluster, where Tk 8.6.16 steps by character. The index unit `graphemes` is an addition of ztk.}
    difference {An error of a widget command has the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TK TEXT BAD_INDEX`, `TK LOOKUP TEXT_TAG`, or `TCL WRONGARGS`.}
    see {entry scrollbar canvas {text insert} {text tag} {text mark}}
    example {
        text .notes -width 40 -height 10
        .notes insert end "First line\nSecond line"
        .notes get 2.0 2.end
    } {Second line}
    example {
        text .styled
        .styled insert end "Warning: " bold "disk full"
        .styled tag configure bold -font {Helvetica 12 bold}
        .styled tag ranges bold
    } {1.0 1.9}
    example {winfo class [text .go]} Text
    error {text .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        text .twice
        text .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {text .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {text} {wrong # args: should be "text pathName ?-option value ...?"} {TCL WRONGARGS}
    option -autoseparators {
        value BOOLEAN
        type boolean
        default 1
        dbname autoSeparators
        dbclass AutoSeparators
        summary {Whether the text adds undo separators by itself.}
        description {
            With `-undo` on and a true value, the text puts a separator in the undo stack at each change of the kind of edit, such as from typing to a deletion. With a false value, only `edit separator` adds separators.
        }
        example {
            text .autoseparators -autoseparators 0
            .autoseparators cget -autoseparators
        } 0
        error {text .autoseparators2 -autoseparators maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-width 24 -height 3}
        value COLOR
        type color
        default {#ffffff}
        dbname background
        dbclass Background
        summary {The background color of the text.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            text .background -background {#336699}
            .background cget -background
        } {#336699}
        error {text .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -blockcursor {
        value BOOLEAN
        type boolean
        default 0
        dbname blockCursor
        dbclass BlockCursor
        summary {Whether the insertion cursor is a block.}
        description {
            In Tk, a true value draws the insertion cursor as a block over a character. ztk stores the value with no effect: the cursor is a bar.
        }
        example {
            text .blockcursor -blockcursor 1
            .blockcursor cget -blockcursor
        } 1
        error {text .blockcursor2 -blockcursor maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -borderwidth {
        look {0 1 4} -with {-width 24 -height 3 -relief solid}
        value DISTANCE
        type {screen distance}
        default 1
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the text.}
        description {
            The width of the border around the text. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            text .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {text .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default xterm
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the text.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            text .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {text .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -direction {
        value {auto|ltr|rtl}
        type word
        default auto
        dbname direction
        dbclass Direction
        summary {The direction of each paragraph: from its first strong letter, left to right, or right to left.}
        description {
            With `auto`, each paragraph gets the direction of its first strong letter, as in the bidirectional algorithm of Unicode (UAX #9): a paragraph that starts with Hebrew or Arabic goes to the right edge when no tag sets `-justify`. `ltr` and `rtl` set the direction of each paragraph. In each direction a run of the other direction keeps its own order. A bare `configure` does not list the option. This option is an addition of ztk.
        }
        example {
            text .direction -direction rtl
            .direction cget -direction
        } rtl
        error {text .direction2 -direction up} {bad direction "up": must be auto, ltr, or rtl} {TCL LOOKUP INDEX direction up}
    }
    option -endline {
        value LINE
        type integer
        default {}
        dbname {}
        dbclass {}
        summary {The line of the content after the last line that the text shows.}
        description {
            The text shows and gives only the lines of its content before this line, numbered from `1.0` as `-startline` says. An empty value shows the lines up to the last one. A line past the line after the last newline is no line: the text drops the value, as Tk does, and `cget` gives an empty string. An edit through any peer moves the line with the text, and `cget` gives where it is. A value before `-startline` is an error.
        }
        example {
            text .endline
            .endline insert end "one\ntwo\nthree\nfour\nfive\nsix"
            .endline configure -endline 5
            .endline cget -endline
        } 5
        example {
            text .endline3 -endline 5
            .endline3 cget -endline
        } {}
        error {text .endline2 -endline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {text .endline2 -endline x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -exportselection {
        value BOOLEAN
        type boolean
        default 1
        dbname exportSelection
        dbclass ExportSelection
        summary {Whether the selection of the text is also the selection of the application.}
        description {
            In Tk, a true value makes a selection in the text the `PRIMARY` selection, and `selection get` gives it. ztk stores the value with no effect: the selection of the text is not the `PRIMARY` selection.
        }
        example {
            text .exportselection -exportselection 0
            .exportselection cget -exportselection
        } 0
        error {text .exportselection2 -exportselection maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-width 24 -height 3}
        value FONT
        type font
        default TkFixedFont
        dbname font
        dbclass Font
        summary {The font of the text.}
        description {
            A font name, such as `TkDefaultFont`, or a font description, such as `{Helvetica 12 bold}`. A family that does not exist falls back to a font of the system.
        }
        example {
            text .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {text .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {text .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -foreground {
        look {#b91c1c #2563eb} -with {-width 24 -height 3}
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
            text .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {text .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -height {
        look {2 4} -with {-width 24}
        value LINES
        type {screen distance}
        default 24
        dbname height
        dbclass Height
        summary {The height of the text in lines of the font.}
        description {
            The text asks for room for this count of lines of `-font`.
        }
        example {
            text .height -height 4
            .height cget -height
        } 4
        error {text .height2 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .height2 -height x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the text has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the text does not have the focus. ztk stores the value with no effect.
        }
        example {
            text .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {text .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the text has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the text has the focus. ztk stores the value with no effect.
        }
        example {
            text .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {text .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 1
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the text that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            text .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {text .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -inactiveselectbackground {
        value COLOR
        type color
        default {#c3c3c3}
        dbname inactiveSelectBackground
        dbclass Foreground
        summary {The background color of the selection while the text has no focus.}
        description {
            An empty value hides the selection while the text has no focus.
        }
        example {
            text .inactiveselectbackground -inactiveselectbackground {#336699}
            .inactiveselectbackground cget -inactiveselectbackground
        } {#336699}
        error {text .inactiveselectbackground2 -inactiveselectbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -insertbackground {
        value COLOR
        type color
        default {#000000}
        dbname insertBackground
        dbclass Foreground
        summary {The color of the insertion cursor.}
        description {
            The color of the bar that marks the place of the next typed character.
        }
        example {
            text .insertbackground -insertbackground {#336699}
            .insertbackground cget -insertbackground
        } {#336699}
        error {text .insertbackground2 -insertbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -insertborderwidth {
        value DISTANCE
        type {screen distance}
        default 0
        dbname insertBorderWidth
        dbclass BorderWidth
        summary {The width of the border of the insertion cursor.}
        description {
            In Tk, the insertion cursor can have a 3-D border of this width. ztk stores the value with no effect.
        }
        example {
            text .insertborderwidth -insertborderwidth 4
            .insertborderwidth cget -insertborderwidth
        } 4
        error {text .insertborderwidth2 -insertborderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .insertborderwidth2 -insertborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -insertofftime {
        value N
        type integer
        default 300
        dbname insertOffTime
        dbclass OffTime
        summary {The time in milliseconds that the insertion cursor is hidden in each blink.}
        description {
            0 stops the blink, and the cursor stays on.
        }
        example {
            text .insertofftime -insertofftime 5
            .insertofftime cget -insertofftime
        } 5
        error {text .insertofftime2 -insertofftime x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {text .insertofftime2 -insertofftime x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -insertontime {
        value N
        type integer
        default 600
        dbname insertOnTime
        dbclass OnTime
        summary {The time in milliseconds that the insertion cursor shows in each blink.}
        description {
            The cursor blinks only while the text has the focus and `-insertofftime` is more than 0.
        }
        example {
            text .insertontime -insertontime 5
            .insertontime cget -insertontime
        } 5
        error {text .insertontime2 -insertontime x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {text .insertontime2 -insertontime x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -insertunfocussed {
        value WORD
        type insertunfocussed
        default none
        dbname insertUnfocussed
        dbclass InsertUnfocussed
        summary {How the insertion cursor shows while the text has no focus.}
        description {
            In Tk, `none` hides the cursor, `hollow` draws an outline, and `solid` draws the cursor as with the focus. ztk stores the value with no effect.
        }
        values {hollow none solid}
        example {
            text .insertunfocussed -insertunfocussed hollow
            .insertunfocussed cget -insertunfocussed
        } hollow
        error {text .insertunfocussed2 -insertunfocussed bogus} {bad insertunfocussed "bogus": must be hollow, none, or solid} {TCL LOOKUP INDEX insertunfocussed bogus}
    }
    option -insertwidth {
        value DISTANCE
        type {screen distance}
        default 2
        dbname insertWidth
        dbclass InsertWidth
        summary {The width of the insertion cursor.}
        description {
            A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            text .insertwidth -insertwidth 4
            .insertwidth cget -insertwidth
        } 4
        error {text .insertwidth2 -insertwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .insertwidth2 -insertwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -locale {
        value LOCALE
        type locale
        default C
        dbname locale
        dbclass Locale
        tcl 9.1
        summary {The locale of the text, in Tcl 9.1 mode.}
        description {
            A language of 2 or 3 letters, with an optional script, region, and variant, or `C`. The value keeps the canonical form of Tk 9.1: `AB_cd.utf8` is `ab_CD`, `ca_es_valencia` is `ca_ES@valencia`, and `POSIX` is `C`. ztk stores the locale and does not change the text with it. Tk 9 has this option, so it exists only in Tcl 9.1 mode.
        }
        example {
            text .locale -locale ABC_de.utf8
            .locale cget -locale
        } abc_DE
        error {text .locale2 -locale x} {Invalid locale} NONE -tcl 9.1
    }
    option -maxundo {
        value N
        type integer
        default 0
        dbname maxUndo
        dbclass MaxUndo
        summary {The largest count of edits that the undo stack keeps.}
        description {
            0 or less keeps each edit. A separator ends one edit.
        }
        example {
            text .maxundo -maxundo 5
            .maxundo cget -maxundo
        } 5
        error {text .maxundo2 -maxundo x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {text .maxundo2 -maxundo x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -padx {
        look {1 8 16} -with {-width 24 -height 3}
        value DISTANCE
        type {screen distance}
        default 1
        dbname padX
        dbclass Pad
        summary {The space at the left and the right of the content.}
        description {
            The space between the text and the left and the right sides. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            text .padx -padx 4
            .padx cget -padx
        } 4
        error {text .padx2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .padx2 -padx x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -pady {
        look {1 8 16} -with {-width 24 -height 3}
        value DISTANCE
        type {screen distance}
        default 1
        dbname padY
        dbclass Pad
        summary {The space above and below the content.}
        description {
            The space between the text and the top and the bottom. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            text .pady -pady 4
            .pady cget -pady
        } 4
        error {text .pady2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .pady2 -pady x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-width 24 -height 3 -borderwidth 4} -note {The modern theme draws each relief but `flat` with the same border.}
        value RELIEF
        type relief
        default sunken
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. The theme draws the border, and the CSS of the theme can give a relief its own look with `border-style`.
        }
        values {flat groove raised ridge solid sunken}
        example {
            text .relief -relief groove
            .relief cget -relief
        } groove
        error {text .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -selectbackground {
        look {#fde68a #bfdbfe} -with {-width 24 -height 3}
        value COLOR
        type color
        default {#c3c3c3}
        dbname selectBackground
        dbclass Foreground
        summary {The background color of the selected text.}
        description {
            The color behind the characters of the selection. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            text .selectbackground -selectbackground {#336699}
            .selectbackground cget -selectbackground
        } {#336699}
        error {text .selectbackground2 -selectbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -selectborderwidth {
        value DISTANCE
        type {screen distance}
        default 0
        dbname selectBorderWidth
        dbclass BorderWidth
        summary {The width of the border around the selection.}
        description {
            In Tk, the selection can have a 3-D border of this width. ztk stores the value with no effect.
        }
        example {
            text .selectborderwidth -selectborderwidth 4
            .selectborderwidth cget -selectborderwidth
        } 4
        error {text .selectborderwidth2 -selectborderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .selectborderwidth2 -selectborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -selectforeground {
        look {#b91c1c #2563eb} -with {-width 24 -height 3}
        value COLOR
        type color
        default {#000000}
        dbname selectForeground
        dbclass Background
        summary {The text color of the selected text.}
        description {
            The color of the characters of the selection.
        }
        example {
            text .selectforeground -selectforeground {#336699}
            .selectforeground cget -selectforeground
        } {#336699}
        error {text .selectforeground2 -selectforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -setgrid {
        value BOOLEAN
        type boolean
        default 0
        dbname setGrid
        dbclass SetGrid
        summary {Whether the text sets a grid for the size of its toplevel.}
        description {
            In Tk, a true value makes the window manager resize the toplevel in steps of one line and one character. ztk stores the value with no effect.
        }
        example {
            text .setgrid -setgrid 1
            .setgrid cget -setgrid
        } 1
        error {text .setgrid2 -setgrid maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -spacing1 {
        look {0 8} -with {-width 24 -height 3}
        value DISTANCE
        type {screen distance}
        default 0
        dbname spacing1
        dbclass Spacing
        summary {The space above each line of the text.}
        description {
            The space above the first display line of each line of the text. A tag can set its own value.
        }
        example {
            text .spacing1 -spacing1 4
            .spacing1 cget -spacing1
        } 4
        error {text .spacing12 -spacing1 x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .spacing12 -spacing1 x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -spacing2 {
        value DISTANCE
        type {screen distance}
        default 0
        dbname spacing2
        dbclass Spacing
        summary {The space between the display lines of a wrapped line.}
        description {
            The space between two display lines of one line that wraps. A tag can set its own value.
        }
        example {
            text .spacing2 -spacing2 4
            .spacing2 cget -spacing2
        } 4
        error {text .spacing22 -spacing2 x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .spacing22 -spacing2 x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -spacing3 {
        value DISTANCE
        type {screen distance}
        default 0
        dbname spacing3
        dbclass Spacing
        summary {The space below each line of the text.}
        description {
            The space below the last display line of each line of the text. A tag can set its own value.
        }
        example {
            text .spacing3 -spacing3 4
            .spacing3 cget -spacing3
        } 4
        error {text .spacing32 -spacing3 x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {text .spacing32 -spacing3 x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -startline {
        value LINE
        type integer
        default {}
        dbname {}
        dbclass {}
        summary {The first line of the content that the text shows.}
        description {
            The text shows and gives only the lines of its content from this line, and this line is `1.0` for it: `index`, `get`, `tag ranges`, and `search` see only those lines, so two peers can give other indexes for one place. A mark out of the lines is no index, and `insert` and `current` go to the nearest edge. An undo still edits the whole content. An empty value shows the lines from the first one. A peer of `peer create` gets the lines of the text that made it.
        }
        example {
            text .startline -startline 2
            .startline cget -startline
        } 2
        error {text .startline2 -startline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {text .startline2 -startline x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -state {
        value STATE
        type state
        default normal
        dbname state
        dbclass State
        summary {Whether a script and the user can change the text.}
        description {
            `disabled` blocks `insert`, `delete`, `replace`, and the keys of the user, so the text is read only. `normal` allows each change.
        }
        values {disabled normal}
        example {
            text .state -state disabled
            .state insert end abc
            .state get 1.0 end-1c
        } {} -note {A disabled text keeps its content.}
        error {text .state2 -state busy} {bad state "busy": must be disabled or normal} {TCL LOOKUP INDEX state busy}
    }
    option -tabs {
        value LIST
        type string
        default {}
        dbname tabs
        dbclass Tabs
        summary {The tab stops of the text.}
        description {
            A list of distances, each one with an optional alignment after it: `left`, `right`, `center`, or `numeric`, or an abbreviation such as `r`. An empty value puts a tab stop at each 8 average characters.
        }
        example {
            text .tabs -tabs {2c left 4c right}
            .tabs cget -tabs
        } {2c left 4c right}
        noerrors {ztk stores each value with no check. Tk 8.6.16 gives the error `bad screen distance` for a bad distance.}
    }
    option -tabstyle {
        value WORD
        type tabstyle
        default tabular
        dbname tabStyle
        dbclass TabStyle
        summary {How the text finds the tab stop of a tab character.}
        description {
            In Tk, `tabular` gives each tab character of a line its own tab stop, and `wordprocessor` uses the next tab stop after the place of the tab character. ztk stores the value with no effect.
        }
        values {tabular wordprocessor}
        example {
            text .tabstyle -tabstyle wordprocessor
            .tabstyle cget -tabstyle
        } wordprocessor
        error {text .tabstyle2 -tabstyle bogus} {bad tabstyle "bogus": must be tabular or wordprocessor} {TCL LOOKUP INDEX tabstyle bogus}
    }
    option -takefocus {
        value TEXT
        type string
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the text.}
        description {
            `1` puts the text in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            text .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -undo {
        value BOOLEAN
        type boolean
        default 0
        dbname undo
        dbclass Undo
        summary {Whether the text keeps an undo stack.}
        description {
            With a true value, each change goes on the undo stack, and `edit undo` and `edit redo` work.
        }
        example {
            text .undo -undo 1
            .undo insert end hello
            .undo edit undo
            .undo get 1.0 end-1c
        } {}
        error {text .undo2 -undo maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -width {
        look {12 24} -with {-height 3}
        value CHARS
        type integer
        default 80
        dbname width
        dbclass Width
        summary {The width of the text in average characters of the font.}
        description {
            The text asks for room for this count of characters of `-font`.
        }
        example {
            text .width -width 5
            .width cget -width
        } 5
        error {text .width2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {text .width2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -wrap {
        look {none char word} -with {-width 14 -height 4}
        value WORD
        type wrap
        default char
        dbname wrap
        dbclass Wrap
        summary {How the text breaks a line longer than its width.}
        description {
            `char` breaks a line at any character, `word` breaks it at a space, and `none` breaks no line, so a long line goes past the right side.
        }
        values {char none word}
        example {
            text .wrap -wrap none
            .wrap cget -wrap
        } none
        error {text .wrap2 -wrap bogus} {bad wrap "bogus": must be char, none, or word} {TCL LOOKUP INDEX wrap bogus}
    }
    option -xscrollcommand {
        value SCRIPT
        type script
        default {}
        dbname xScrollCommand
        dbclass ScrollCommand
        summary {A command prefix that the text calls when its horizontal view changes.}
        description {
            The text calls the prefix with two fractions, the first and the last visible part of the content, from 0 to 1. The usual value is `{.sb set}` for a scrollbar `.sb`.
        }
        example {
            text .xscrollcommand -xscrollcommand {set ::done 1}
            .xscrollcommand cget -xscrollcommand
        } {set ::done 1}
        noerrors {ztk stores each value of the option with no check.}
    }
    option -yscrollcommand {
        value SCRIPT
        type script
        default {}
        dbname yScrollCommand
        dbclass ScrollCommand
        summary {A command prefix that the text calls when its vertical view changes.}
        description {
            The text calls the prefix with two fractions, the first and the last visible part of the content, from 0 to 1. The usual value is `{.sb set}` for a scrollbar `.sb`.
        }
        example {
            text .yscrollcommand -yscrollcommand {set ::done 1}
            .yscrollcommand cget -yscrollcommand
        } {set ::done 1}
        noerrors {ztk stores each value of the option with no check.}
    }

    option -autocorrect {
        value BOOLEAN
        type boolean
        default 0
        dbname autoCorrect
        dbclass AutoCorrect
        summary {Replaces a word with the correction of the system when a separator ends it.}
        description {
            With 1, a space or one of `. , ; : ! ?` that the user types right after a word replaces the word with the automatic correction of the spell check of the system, when the system gives one that differs. The replace and the typed character are one undo step. A text widget with `-show` gets no correction. The default is 0, as the option rewrites what the user types, and the option database can turn it on: `option add *Text.autoCorrect 1`. The option acts on macOS, where the system has a correction; on another platform it has no effect yet. This option is an addition of ztk.
        }
        example {
            text .autocorrect -autocorrect 1
            .autocorrect cget -autocorrect
        } {1}
        error {text .autocorrect2 -autocorrect maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -spellcheck {
        value BOOLEAN
        type boolean
        default 0
        dbname spellCheck
        dbclass SpellCheck
        summary {Underlines the misspelled words with the spell check of the system.}
        description {
            With 1, the text widget draws a wavy line under each word that the spell check of the system does not know, in the color `spelling-error` of the theme, and the text menu offers the suggestions for the word: with Add to dictionary and Ignore in the Windows look, and with Ignore Spelling and Learn Spelling in the macOS look. A disabled text widget gets no check. The check runs on the visible text after a pause of 300 ms in the typing. The default is 0, as a text widget often holds names or code, and the option database can turn it on: `option add *Text.spellCheck 1`. Windows and macOS have the spell check of the system; on another platform the option has no effect yet. This option is an addition of ztk.
        }
        example {
            text .spellcheck -spellcheck 1
            .spellcheck cget -spellcheck
        } {1}
        error {text .spellcheck2 -spellcheck maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -spelllanguage {
        value LANGUAGE
        type string
        default {}
        dbname spellLanguage
        dbclass SpellLanguage
        summary {The language of the spell check, such as `en-US` or `fr-FR`.}
        description {
            A language tag of BCP 47. Empty: the language of the user. A language with no dictionary on the system gives no underline. A change clears the words that the text widget checked. This option is an addition of ztk.
        }
        example {
            text .spelllanguage -spelllanguage de-DE
            .spelllanguage cget -spelllanguage
        } {de-DE}
        noerrors {Each string is a valid language: a tag with no dictionary gives no check.}
    }
    subcommand bbox {
        synopsis {PATHNAME bbox INDEX}
        summary {Gives the box of the character at INDEX.}
        description {
            Gives four integers: the x and the y of the top left corner of the visible part of the character, its width, and its height, in pixels from the corner of the text. A character out of the view gives an empty list.
        }
        returns {A list of four integers, or an empty list.}
        see {{text dlineinfo} {text see}}
        example {
            text .bb
            .bb insert end hello
            pack .bb
            update
            llength [.bb bbox 1.0]
        } 4
        error {text .bb2; .bb2 bbox bogus} {bad text index "bogus"} {TK TEXT BAD_INDEX}
    }

    subcommand compare {
        synopsis {PATHNAME compare INDEX1 OP INDEX2}
        summary {Compares two indices.}
        description {
            OP is `<`, `<=`, `==`, `>=`, `>`, or `!=`. Gives 1 when the place of INDEX1 has that relation to the place of INDEX2, and 0 when it does not.
        }
        returns {1 or 0.}
        see {{text index}}
        example {
            text .cm
            .cm insert end "abc\ndef"
            .cm compare 1.0 < 2.0
        } 1
        error {text .cm2; .cm2 compare 1.0 << 2.0} {bad comparison operator "<<": must be <, <=, ==, >=, >, or !=} {NONE}
    }

    subcommand count {
        synopsis {PATHNAME count ?OPTION ...? INDEX1 INDEX2}
        summary {Counts the characters, the lines, or other units between two indices.}
        description {
            Counts from INDEX1 to INDEX2. A count is negative when INDEX2 is before INDEX1. The options name the units, and the default is `-indices`:

            - `-chars` and `-indices`: characters, with or without the images and the widgets.
            - `-displaychars` and `-displayindices`: the same, with no elided text.
            - `-lines` and `-displaylines`: lines of the content and display lines.
            - `-xpixels` and `-ypixels`: pixels.
            - `-update`: updates the layout before a count of pixels.

            With more than one unit, gives a list of the counts in the order of the options.
        }
        returns {An integer, or a list of integers.}
        see {{text index}}
        example {
            text .co
            .co insert end "hello world\nline two"
            .co count 1.0 2.0
        } 12
        example {
            text .co2
            .co2 insert end "a\nb\nc"
            .co2 count -chars -lines 1.0 end
        } {6 3}
        error {text .co3; .co3 count -bogus 1.0 2.0} {bad option "-bogus" must be -chars, -displaychars, -displayindices, -displaylines, -indices, -lines, -update, -xpixels, or -ypixels} {NONE} -tcl 8.6
        error {text .co3; .co3 count -bogus 1.0 2.0} {bad option "-bogus": must be -chars, -displaychars, -displayindices, -displaylines, -indices, -lines, -update, -xpixels, or -ypixels} {NONE} -tcl 9.1
    }

    subcommand debug {
        synopsis {PATHNAME debug ?BOOLEAN?}
        summary {Gives or sets the debug flag of the text widgets.}
        description {
            The flag is one flag for each text widget of the app, as in Tk. In Tk, a true value makes the text widgets check their data structures after each change. ztk makes no check. With a true value, each text sets the global variables of the trace of Tk at a redisplay: `tk_textRelayout` and `tk_textRedraw` get the display lines that it laid out and drew, and `tk_textHeightCalc` gets the display lines of the lines that an edit changed.
        }
        returns {The flag with no argument, else an empty string.}
        see {{text configure}}
        example {
            text .db
            .db debug 1
            .db debug
        } 1
        noerrors {Each value is stored as a flag.}
    }

    subcommand delete {
        synopsis {PATHNAME delete INDEX1 ?INDEX2? ?INDEX1 INDEX2 ...?}
        summary {Deletes the content from INDEX1 up to INDEX2.}
        description {
            Deletes the characters, the images, and the widgets from INDEX1 up to the place before INDEX2. With no INDEX2, deletes the one character at INDEX1. More pairs delete more ranges. The last newline of the content stays. A text with `-state disabled` keeps its content.
        }
        returns {An empty string.}
        see {{text insert} {text replace}}
        example {
            text .de
            .de insert end "hello world"
            .de delete 1.0 1.6
            .de get 1.0 1.end
        } world
        error {text .de2; .de2 delete} {wrong # args: should be ".de2 delete index1 ?index2 ...?"} {TCL WRONGARGS}
    }

    subcommand dlineinfo {
        synopsis {PATHNAME dlineinfo INDEX}
        summary {Gives the box of the display line of INDEX.}
        description {
            Gives five integers: the x and the y of the display line, its width, its height, and the distance from its top to its baseline. The width of a display line that wraps ends at the right edge of the text. A line out of the view gives an empty list.
        }
        returns {A list of five integers, or an empty list.}
        see {{text bbox}}
        example {
            text .dl
            .dl insert end hello
            pack .dl
            update
            llength [.dl dlineinfo 1.0]
        } 5
        error {text .dl2; .dl2 dlineinfo bogus} {bad text index "bogus"} {TK TEXT BAD_INDEX}
    }

    subcommand dump {
        synopsis {PATHNAME dump ?OPTION ...? INDEX1 ?INDEX2?}
        summary {Gives the text, the tags, the marks, the images, and the widgets of a range.}
        description {
            Gives a list of triples: a kind, a value, and an index. The kinds are `text`, `mark`, `tagon`, `tagoff`, `image`, and `window`. The options `-text`, `-mark`, `-tag`, `-image`, and `-window` select kinds, and `-all` selects each kind, the default. With `-command SCRIPT`, the text calls SCRIPT with the three words of each triple in place of a result. With no INDEX2, dumps the one character at INDEX1.
        }
        returns {A list of triples, or an empty string with `-command`.}
        see {{text get}}
        example {
            text .du
            .du insert end abc
            .du tag add b 1.0 1.2
            .du dump -tag 1.0 end
        } {tagon b 1.0 tagoff b 1.2}
        example {
            text .du2
            .du2 insert end abc
            .du2 mark set here 1.1
            .du2 dump -mark 1.0 1.2
        } {mark here 1.1}
        error {text .du3; .du3 dump} {Usage: .du3 dump ?-all -image -text -mark -tag -window? ?-command script? index ?index2?} {TCL WRONGARGS}
    }

    subcommand edit {
        synopsis {PATHNAME edit canredo}
        synopsis {PATHNAME edit canundo}
        synopsis {PATHNAME edit modified ?BOOLEAN?}
        synopsis {PATHNAME edit redo}
        synopsis {PATHNAME edit reset}
        synopsis {PATHNAME edit separator}
        synopsis {PATHNAME edit undo}
        summary {Works on the undo stack and the modified flag.}
        description {
            The undo stack works with `-undo 1`:

            - `canundo` and `canredo`: give 1 when an undo or a redo is possible.
            - `modified`: gives the modified flag, or sets it with BOOLEAN. Each change of the content sets the flag, and a change of the flag sends `<<Modified>>`.
            - `undo`: undoes the last edit, back to the last separator. With no edit, gives the error `nothing to undo`. With Tcl 9, it gives the ranges that it changed, as a list of start and end indices, with the ranges that touch made one, as in Tk 9.1.
            - `redo`: does again the last undone edit. With Tcl 9, it gives the ranges that it changed, as `undo` does.
            - `reset`: empties the undo stack and the redo stack.
            - `separator`: ends the current edit in the undo stack.
        }
        returns {1 or 0 for `canundo`, `canredo`, and `modified` with no BOOLEAN; the list of ranges of `undo` and `redo` with Tcl 9; else an empty string.}
        see {{text configure}}
        example {
            text .ed -undo 1
            .ed insert end hello
            .ed edit undo
            .ed get 1.0 end-1c
        } {}
        example {
            text .ed5 -undo 1 -autoseparators 0
            .ed5 insert end "one two"
            .ed5 edit separator
            .ed5 insert 1.3 " and"
            .ed5 edit undo
        } {1.3 1.7} -tcl 9.1 -note {With Tcl 9.1, `edit undo` gives the range that it changed.}
        example {
            text .ed2
            .ed2 insert end x
            .ed2 edit modified
        } 1
        error {text .ed3; .ed3 edit bogus} {bad edit option "bogus": must be canundo, canredo, modified, redo, reset, separator, or undo} {TCL LOOKUP INDEX {edit option} bogus}
        error {text .ed4 -undo 1; .ed4 edit undo} {nothing to undo} {NONE}
    }

    subcommand get {
        synopsis {PATHNAME get ?-displaychars? ?--? INDEX1 ?INDEX2 ...?}
        summary {Gives the characters from INDEX1 up to INDEX2.}
        description {
            Gives the characters from INDEX1 up to the place before INDEX2, or the one character at INDEX1. With more pairs of indices, gives a list of the texts of the ranges. With `-displaychars`, leaves out the elided text. Images and widgets give no characters.
        }
        returns {The text, or a list of texts.}
        see {{text insert} {text dump}}
        example {
            text .ge
            .ge insert end "abc\ndef"
            .ge get 1.0 end
        } "abc\ndef\n" -note {The content always ends with a newline.}
        example {
            text .ge2
            .ge2 insert end "abc\ndef"
            .ge2 get 1.0 1.2 2.0 2.1
        } {ab d}
        error {text .ge3; .ge3 get} {wrong # args: should be ".ge3 get ?-displaychars? ?--? index1 ?index2 ...?"} {TCL WRONGARGS}
        option -displaychars {
            type {flag}
            summary {Leaves out the elided text.}
        }
    }

    subcommand image {
        synopsis {PATHNAME image cget INDEX OPTION}
        synopsis {PATHNAME image configure INDEX ?OPTION? ?VALUE? ?OPTION VALUE ...?}
        synopsis {PATHNAME image create INDEX ?OPTION VALUE ...?}
        synopsis {PATHNAME image names}
        summary {Puts images into the content, and gives or sets their options.}
        description {
            `create` puts an image at INDEX and gives the name of the image in the text. The name is also an index. The options of an embedded image are:

            - `-image IMAGE`: the image of `image create`.
            - `-name NAME`: the name in the text. The default is the name of the image, with a number after it when the name is in use.
            - `-align WHERE`: `top`, `center`, `bottom`, or `baseline` in the line.
            - `-padx DISTANCE` and `-pady DISTANCE`: the space around the image.

            `cget` and `configure` work on the image at INDEX. `names` gives the names of the images in the text.
        }
        returns {The name of the image for `create`, a list for `names`, else as `cget` and `configure`.}
        see {{text window} {text dump}}
        example {
            image create photo dot -width 4 -height 4
            text .im
            .im insert end abc
            .im image create 1.1 -image dot
            .im image names
        } dot
        example {
            image create photo dot2 -width 4 -height 4
            text .im2
            .im2 image create end -image dot2 -padx 3
            .im2 image cget dot2 -padx
        } 3
        error {text .im3; .im3 image bogus} {bad option "bogus": must be cget, configure, create, or names} {TCL LOOKUP INDEX option bogus}
        error {text .im4; .im4 image cget nope -padx} {bad text index "nope"} {TK TEXT BAD_INDEX}
    }

    subcommand index {
        synopsis {PATHNAME index INDEX}
        summary {Gives the LINE.CHAR form of an index.}
        description {
            Changes an index of any form to the form LINE.CHAR. An index past the end gives the place of `end`.
        }
        returns {An index of the form LINE.CHAR.}
        see {{text compare}}
        example {
            text .ix
            .ix insert end "hello world"
            .ix index "1.0 lineend"
        } 1.11
        example {
            text .ix2
            .ix2 insert end "abc\ndef"
            .ix2 index "end - 1 chars"
        } 2.3
        error {text .ix3; .ix3 index bogus} {bad text index "bogus"} {TK TEXT BAD_INDEX}
    }

    subcommand insert {
        synopsis {PATHNAME insert INDEX TEXT ?TAGS? ?TEXT TAGS ...?}
        summary {Inserts text at INDEX, with optional tags.}
        description {
            Puts TEXT before the character at INDEX. TAGS is a list of tags for the new text. With more pairs, each TEXT gets its own TAGS. With no TAGS, the new text gets the tags that the characters at both sides of it have. A text with `-state disabled` keeps its content.
        }
        returns {An empty string.}
        see {{text delete} {text get} {text tag}}
        example {
            text .in
            .in insert end "hello world"
            .in insert 1.5 ","
            .in get 1.0 1.end
        } {hello, world}
        example {
            text .in2
            .in2 insert end Bold bold " and " {} Italic italic
            .in2 tag names 1.0
        } bold
        error {text .in3; .in3 insert} {wrong # args: should be ".in3 insert index chars ?tagList chars tagList ...?"} {TCL WRONGARGS}
    }

    subcommand locale {
        synopsis {PATHNAME locale INDEX}
        tcl 9.1
        summary {Gives the locale of the text at an index, in Tcl 9.1 mode.}
        description {
            Gives the locale that a tag sets at INDEX. ztk has no `-locale` of a tag, so the result is an empty string, as in Tk 9.1 for text with no such tag. Tk 9 has this subcommand, so it exists only in Tcl 9.1 mode.
        }
        returns {An empty string.}
        see {{text configure}}
        example {
            text .lc
            .lc insert end "hello"
            .lc locale 1.0
        } C -note {The -locale of the widget, "C" by default.}
        error {text .lc2; .lc2 locale} {wrong # args: should be ".lc2 locale index"} {TCL WRONGARGS} -tcl 9.1
        error {text .lc3; .lc3 locale bogus} {bad text index "bogus"} {TK TEXT BAD_INDEX} -tcl 9.1
    }

    subcommand mark {
        synopsis {PATHNAME mark gravity MARK ?DIRECTION?}
        synopsis {PATHNAME mark names}
        synopsis {PATHNAME mark next INDEX}
        synopsis {PATHNAME mark previous INDEX}
        synopsis {PATHNAME mark set MARK INDEX}
        synopsis {PATHNAME mark unset ?MARK ...?}
        summary {Works on the marks: names for places between characters.}
        description {
            A mark is between two characters, and it moves with the text around it. The marks `insert` and `current` always exist.

            - `gravity`: gives or sets the side that the mark sticks to when text goes in at the mark: `right`, the default, or `left`.
            - `names`: gives the name of each mark.
            - `next` and `previous`: give the first mark at or after INDEX, or before INDEX, or an empty string.
            - `set`: puts MARK at INDEX, and makes MARK if it does not exist.
            - `unset`: removes each MARK. A MARK that does not exist is not an error.
        }
        returns {A list, a mark, a direction, or an empty string.}
        see {{text index}}
        example {
            text .mk
            .mk insert end "hello world"
            .mk mark set start 1.6
            .mk insert 1.0 ">> "
            .mk index start
        } 1.9 -note {The mark moves with the text.}
        example {
            text .mk2
            .mk2 mark set m 1.0
            .mk2 mark gravity m left
            .mk2 mark gravity m
        } left
        error {text .mk3; .mk3 mark bogus} {bad mark option "bogus": must be gravity, names, next, previous, set, or unset} {TCL LOOKUP INDEX {mark option} bogus}
        error {text .mk4; .mk4 mark gravity nosuch} {there is no mark named "nosuch"} {NONE}
    }

    subcommand peer {
        synopsis {PATHNAME peer create NEWPATHNAME ?OPTION VALUE ...?}
        synopsis {PATHNAME peer names}
        summary {Makes a text that shows the same content, or gives the peers of the text.}
        description {
            `create` makes the text NEWPATHNAME with the options given, as `text` does, and gives it the content of PATHNAME. The peers share the text, the tags with their options and ranges, the marks, the embeds, the undo stack, and the flag of `edit modified`; an edit in one peer shows in each one. Each peer has its own options, view, `insert` and `current` marks, and selection (the ranges of `sel`). A new peer starts with `insert` and `current` at `1.0` and no selection.

            The edits go on the undo stack by the `-undo` of the peer that set it last, and `cget -undo` gives the option of each peer. The content stays while one peer exists.

            `names` gives the other peers, in the order of their creation.
        }
        returns {NEWPATHNAME for `create`, and a list of path names for `names`.}
        see {{text configure} {text edit}}
        example {
            text .pe
            .pe insert end "shared text"
            .pe peer create .pe.p
            list [.pe.p get 1.0 1.end] [.pe peer names] [.pe.p peer names]
        } {{shared text} .pe.p .pe}
        example {
            text .pf
            .pf insert end "one two"
            .pf peer create .pf2
            .pf tag add sel 1.0 1.3
            .pf2 insert 1.0 "> "
            list [.pf tag ranges sel] [.pf2 tag ranges sel]
        } {{1.2 1.5} {}}
        error {text .pe2; .pe2 peer create .pe2.p -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {text .pe3; .pe3 peer bogus} {bad peer option "bogus": must be create or names} {TCL LOOKUP INDEX {peer option} bogus}
    }

    subcommand pendingsync {
        synopsis {PATHNAME pendingsync}
        summary {Gives whether the layout of the lines has work to do.}
        description {
            Gives 1 when the text has lines with no current layout, and 0 when the layout is current. `sync` brings the layout up to date.
        }
        returns {1 or 0.}
        see {{text sync}}
        example {
            text .pn
            .pn sync
            .pn pendingsync
        } 0
        noerrors {`pendingsync` ignores extra arguments.}
    }

    subcommand replace {
        synopsis {PATHNAME replace INDEX1 INDEX2 TEXT ?TAGS? ?TEXT TAGS ...?}
        summary {Replaces the content from INDEX1 up to INDEX2 with new text.}
        description {
            Deletes the range as `delete` does, and inserts the new text at INDEX1 as `insert` does. With `-undo 1`, the two changes are one edit of the undo stack.
        }
        returns {An empty string.}
        see {{text delete} {text insert}}
        example {
            text .rp
            .rp insert end "hello world"
            .rp replace 1.0 1.5 HELLO
            .rp get 1.0 1.end
        } {HELLO world}
        error {text .rp2; .rp2 replace 1.0} {wrong # args: should be ".rp2 replace index1 index2 chars ?tagList chars tagList ...?"} {TCL WRONGARGS}
    }

    subcommand scan {
        synopsis {PATHNAME scan mark X Y}
        synopsis {PATHNAME scan dragto X Y}
        summary {Scrolls the text by a drag of the mouse.}
        description {
            `scan mark` keeps the point X,Y and the current view. `scan dragto` then scrolls the view by 10 times the distance from that mark to X,Y. The bindings of the middle button use it.
        }
        returns {An empty string.}
        see {{text yview}}
        example {
            text .sn
            .sn scan mark 0 0
            .sn scan dragto 0 10
        } {}
        error {text .sn2; .sn2 scan bogus 0 0} {bad scan option "bogus": must be mark or dragto} {NONE} -tcl 8.6
        error {text .sn2; .sn2 scan bogus 0 0} {bad scan option "bogus": must be dragto or mark} {NONE} -tcl 9.1
    }

    subcommand search {
        synopsis {PATHNAME search ?SWITCH ...? PATTERN INDEX ?STOPINDEX?}
        summary {Finds a pattern in the content and gives the index of the first match.}
        description {
            Searches from INDEX forward, or backward with `-backwards`, up to STOPINDEX or around the whole content. Gives the index of the start of the first match, or an empty string. The switches are:

            - `-forwards` and `-backwards`: the direction.
            - `-exact` and `-regexp`: the kind of pattern. The default is `-exact`.
            - `-nocase`: a match that ignores the case of the letters.
            - `-count VAR`: sets VAR to the length of the match.
            - `-all`: gives the index of each match.
            - `-nolinestop`, `-elide`, `-overlap`, and `-strictlimits`: the rules of Tk for a regular expression across lines, elided text, overlaps, and STOPINDEX.
            - `--`: ends the switches, for a PATTERN that starts with `-`.
        }
        returns {An index, a list of indices with `-all`, or an empty string.}
        see {{text index}}
        example {
            text .sr
            .sr insert end "hello world\nline two"
            .sr search two 1.0
        } 2.5
        example {
            text .sr2
            .sr2 insert end "Hello world"
            .sr2 search -nocase -count n WORLD 1.0
            set n
        } 5
        error {text .sr3; .sr3 search} {wrong # args: should be ".sr3 search ?switches? pattern index ?stopIndex?"} {TCL WRONGARGS}
    }

    subcommand see {
        synopsis {PATHNAME see INDEX}
        summary {Scrolls the text so that INDEX is visible.}
        description {
            When the place of INDEX is out of the view, the text scrolls to show it. A visible place keeps the view.
        }
        returns {An empty string.}
        see {{text yview}}
        example {
            text .se -height 3
            .se insert end [string repeat "line\n" 50]
            .se see end
        } {}
        error {text .se2; .se2 see bogus} {bad text index "bogus"} {TK TEXT BAD_INDEX}
    }

    subcommand sync {
        synopsis {PATHNAME sync ?-command SCRIPT?}
        summary {Brings the layout of the lines up to date.}
        description {
            With no argument, makes the layout of each line current before it returns. With `-command`, runs SCRIPT at the global level when the layout is current, and returns at once.
        }
        returns {An empty string.}
        see {{text pendingsync}}
        example {
            text .sy
            .sy insert end hello
            .sy sync
        } {}
        noerrors {`sync` ignores a bad argument.}
        option -command {
            type {script}
            summary {Runs SCRIPT when the layout is current, and returns at once.}
        }
    }

    subcommand tag {
        synopsis {PATHNAME tag add TAG INDEX1 ?INDEX2 ...?}
        synopsis {PATHNAME tag bind TAG ?SEQUENCE? ?SCRIPT?}
        synopsis {PATHNAME tag cget TAG OPTION}
        synopsis {PATHNAME tag configure TAG ?OPTION? ?VALUE? ?OPTION VALUE ...?}
        synopsis {PATHNAME tag delete TAG ?TAG ...?}
        synopsis {PATHNAME tag lower TAG ?BELOW?}
        synopsis {PATHNAME tag names ?INDEX?}
        synopsis {PATHNAME tag nextrange TAG INDEX1 ?INDEX2?}
        synopsis {PATHNAME tag prevrange TAG INDEX1 ?INDEX2?}
        synopsis {PATHNAME tag raise TAG ?ABOVE?}
        synopsis {PATHNAME tag ranges TAG}
        synopsis {PATHNAME tag remove TAG INDEX1 ?INDEX2 ...?}
        summary {Works on the tags: names for ranges of the content, with a look and bindings.}
        description {
            A tag marks ranges of characters. The options of a tag change the look of its characters, and a tag with a higher priority wins over a lower tag. The forms are:

            - `add` and `remove`: add the tag to the ranges from each INDEX1 up to INDEX2, or remove it.
            - `bind`: binds SCRIPT to an event on the characters of the tag, as `bind` does for a widget.
            - `cget` and `configure`: give or set the options of the tag.
            - `delete`: removes each TAG, its options, and its bindings.
            - `lower` and `raise`: change the priority of TAG.
            - `names`: gives each tag in the order of priority, or the tags of the character at INDEX.
            - `nextrange` and `prevrange`: give the first range of the tag after INDEX1, or the last range before INDEX1.
            - `ranges`: gives the start and the end of each range of the tag.

            The options of a tag are `-background`, `-foreground`, `-font`, `-justify`, `-lmargin1`, `-lmargin2`, `-lmargincolor`, `-rmargin`, `-rmargincolor`, `-offset`, `-overstrike`, `-overstrikefg`, `-underline`, `-underlinefg`, `-relief`, `-borderwidth`, `-spacing1`, `-spacing2`, `-spacing3`, `-tabs`, `-tabstyle`, `-wrap`, `-elide`, `-selectbackground`, `-selectforeground`, `-bgstipple`, and `-fgstipple`. The tag `sel` is the selection.

            As in Tk, `-justify`, `-lmargin2`, and `-spacing2` come from the first character of each display line that is not elided, and the other options of the layout from the first character of the line. Half of `-spacing2` goes above a display line and half below it. A tab of a display line that is not justified left has no width. A display line goes on over an elided newline, as in Tk: the next line of the text joins it, with the paragraph options of the first line.
        }
        returns {A list for `names`, `ranges`, `nextrange`, and `prevrange`, the value for `cget`, else an empty string.}
        see {{text insert} bind}
        example {
            text .tg
            .tg insert end "hello world"
            .tg tag add hi 1.0 1.5
            .tg tag configure hi -foreground red
            list [.tg tag ranges hi] [.tg tag cget hi -foreground]
        } {{1.0 1.5} red}
        example {
            text .tg2
            .tg2 insert end abc
            .tg2 tag add x 1.0 1.2
            .tg2 tag remove x 1.0 1.1
            .tg2 tag ranges x
        } {1.1 1.2}
        error {text .tg3; .tg3 tag bogus} {bad tag option "bogus": must be add, bind, cget, configure, delete, lower, names, nextrange, prevrange, raise, ranges, or remove} {TCL LOOKUP INDEX {tag option} bogus}
        error {text .tg4; .tg4 tag cget nosuch -foreground} {tag "nosuch" isn't defined in text widget} {NONE}
    }

    subcommand window {
        synopsis {PATHNAME window cget INDEX OPTION}
        synopsis {PATHNAME window configure INDEX ?OPTION? ?VALUE? ?OPTION VALUE ...?}
        synopsis {PATHNAME window create INDEX ?OPTION VALUE ...?}
        synopsis {PATHNAME window names}
        summary {Puts widgets into the content, and gives or sets their options.}
        description {
            `create` puts a widget at INDEX, as one place in the line. The widget must be a child of the text. The options of an embedded widget are:

            - `-window WIDGET`: the widget.
            - `-create SCRIPT`: a script that makes the widget and gives its path name, when the text shows the place with no `-window`.
            - `-align WHERE`: `top`, `center`, `bottom`, or `baseline` in the line.
            - `-padx DISTANCE` and `-pady DISTANCE`: the space around the widget.
            - `-stretch BOOLEAN`: a true value makes the widget as tall as the line.

            `cget` and `configure` work on the widget at INDEX, and the path name of the widget is also an index. `names` gives the path names of the widgets in the text.

            With peers (`peer create`), each peer has the embed in its content, and `-window` belongs to the peer that sets it: the other peers show the space of the embed with no widget. `-create` runs in each peer with no widget at the place, with `%W` the path of that peer, so each peer gets a widget of its own. The delete of the place destroys the widget of each peer, and the destroy of a text destroys its embedded widgets that are not inside it.
        }
        returns {A list for `names`, else as `cget` and `configure`.}
        see {{text image}}
        example {
            text .wi
            button .wi.ok -text OK
            .wi window create end -window .wi.ok -padx 2
            list [.wi window names] [.wi window cget .wi.ok -padx]
        } {.wi.ok 2}
        error {text .wi2; .wi2 window bogus} {bad window option "bogus": must be cget, configure, create, or names} {TCL LOOKUP INDEX {window option} bogus}
        error {text .wi3; .wi3 window create} {wrong # args: should be ".wi3 window create index ?-option value ...?"} {TCL WRONGARGS}
    }

    subcommand xview {
        synopsis {PATHNAME xview}
        synopsis {PATHNAME xview moveto FRACTION}
        synopsis {PATHNAME xview scroll N WHAT}
        summary {Reads or changes the horizontal view of the text.}
        description {
            With no argument, gives two fractions: the first and the last visible part of the width of the longest line, from 0 to 1. `moveto` shows the lines from FRACTION. `scroll` moves the view by N `units` (average characters), N `pages`, or N `pixels`. A long line needs `-wrap none` for a horizontal scroll.
        }
        returns {Two fractions with no argument, else an empty string.}
        see {{text yview} scrollbar}
        example {
            text .xv
            .xv xview
        } {0.0 1.0}
        error {text .xv2; .xv2 xview bogus} {bad option "bogus": must be moveto or scroll} {TCL LOOKUP INDEX option bogus}
    }

    subcommand yview {
        synopsis {PATHNAME yview}
        synopsis {PATHNAME yview INDEX}
        synopsis {PATHNAME yview -pickplace INDEX}
        synopsis {PATHNAME yview moveto FRACTION}
        synopsis {PATHNAME yview scroll N WHAT}
        summary {Reads or changes the vertical view of the text.}
        description {
            With no argument, gives two fractions: the first and the last visible part of the content, from 0 to 1. With INDEX, shows that line at the top. `-pickplace` shows INDEX as `see` does. `moveto` shows the content from FRACTION. `scroll` moves the view by N `units` (display lines), N `pages`, or N `pixels`.
        }
        returns {Two fractions with no argument, else an empty string.}
        see {{text see} {text xview} scrollbar}
        example {
            text .yv
            pack .yv
            .yv insert end hello
            update
            .yv yview
        } {0.0 1.0}
        error {text .yv2; .yv2 yview scroll 1 bogus} {bad argument "bogus": must be units, pages, or pixels} {NONE} -tcl 8.6
        error {text .yv2; .yv2 yview scroll 1 bogus} {bad argument "bogus": must be pages, pixels, or units} {NONE} -tcl 9.1
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the text.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{text configure}}
        example {
            text .cg -wrap word
            .cg cget -wrap
        } word
        error {text .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {text .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure -all}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the text.}
        description {
            With no argument, gives a list with an entry for each option of Tk, in the order of Tk. `-all` gives the options of ztk too: `-spellcheck`, `-spelllanguage`, and `-autocorrect`. With one OPTION, gives its entry, also for an option of ztk: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{text cget}}
        example {
            text .cf -wrap word
            .cf configure -wrap
        } {-wrap wrap Wrap char word}
        example {
            text .cf2
            llength [.cf2 configure]
        } 44 -tcl 8.6
        example {
            text .cf9
            llength [.cf9 configure]
        } 45 -tcl 9.1
        example {
            text .cfa
            llength [.cfa configure -all]
        } 48 -tcl 8.6
        example {
            text .cfb
            llength [.cfb configure -all]
        } 49 -tcl 9.1
        error {text .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {text .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
