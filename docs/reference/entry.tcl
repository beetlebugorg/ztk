# The widget reference: entry. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command entry {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {entry PATHNAME ?OPTION VALUE ...?}
    summary {Makes an entry: a widget that edits one line of text.}
    description {
        Makes an entry widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The user types into the entry, and `get` gives its text. With `-textvariable`, a global variable and the text stay equal.

        The parent of PATHNAME must exist, and PATHNAME must not. An entry is an `Entry` in CSS and for the option database, and `ztk::class` gives it a style class for a stylesheet.

        Many widget commands take an index of a character. An index is one of these forms:

        - A number from 0. A number past the end is the end, and a negative number is 0.
        - `end`: the place after the last character.
        - `insert`: the place of the insertion cursor.
        - `anchor`: the fixed end of the selection, from `selection from` or `selection adjust`.
        - `sel.first` and `sel.last`: the first selected character and the place after the last one. Each gives an error when the entry has no selection.
        - `@X`: the character at the pixel X from the left side of the entry.

        A change of the text from a script runs the validation of `-validate`, as a change of the user does. ztk adds `-placeholder`, a hint text for an empty entry, and an undo of the edits of the user.
    }
    returns {PATHNAME.}
    difference {`-insertborderwidth` is stored with no effect, and `cget` gives the value of the script. Tk 8.6.16 limits the value to half of `-insertwidth`.}
    difference {`-exportselection` and `-selectborderwidth` are stored with no effect.}
    difference {The selection of an entry is not the `PRIMARY` selection, so `selection get` gives an error. In Tk 8.6.16, with `-exportselection 1`, `selection get` gives the selected text.}
    difference {`-placeholder`, `-placeholderforeground`, `-spellcheck`, `-spelllanguage`, and `-autocorrect` are additions of ztk. Tk 8.6.16 has no such options.}
    difference {The size in a `-font` description can have a fraction, such as `{Helvetica 12.5}`. Tk 8.6.16 needs an integer.}
    see {label {entry get} {entry insert} {entry configure}}
    binding <Key> {Inserts the character of the key at the insert cursor, in place of the selection. Tab, Return, Escape, and the keys with Control or Alt insert no text.}
    binding <Key-BackSpace> {Deletes the selection, or the character before the insert cursor.}
    binding <Key-Delete> {Deletes the selection, or the character after the insert cursor.}
    binding <Key-Left> {Moves the insert cursor one character to the left and clears the selection. With Shift, the selection grows or shrinks to the new place.}
    binding <Key-Right> {Moves the insert cursor one character to the right and clears the selection. With Shift, the selection grows or shrinks to the new place.}
    binding <Control-Key-Left> {Moves the insert cursor to the start of the word before it.}
    binding <Control-Key-Right> {Moves the insert cursor to the end of the word after it.}
    binding <Key-Home> {Moves the insert cursor to the start of the text. With Shift, the selection grows to the start. Control-a does the same as Home.}
    binding <Key-End> {Moves the insert cursor to the end of the text. With Shift, the selection grows to the end. Control-e does the same as End.}
    binding <Control-Key-b> {Moves the insert cursor one character back, on Linux. A binding of the app for a key of Emacs comes first: the key then does no edit.}
    binding <Control-Key-f> {Moves the insert cursor one character on, on Linux.}
    binding <Control-Key-h> {Does the same as BackSpace, on Linux.}
    binding <Control-Key-d> {Deletes the character after the insert cursor, on Linux.}
    binding <Control-Key-k> {Deletes the text from the insert cursor to the end, on Linux.}
    binding <Control-Key-t> {Exchanges the characters on the two sides of the insert cursor, on Linux.}
    binding <Meta-Key-b> {Moves the insert cursor to the start of the word before it, on Linux. Meta is the Alt key.}
    binding <Meta-Key-f> {Moves the insert cursor to the end of the word after it, on Linux. With Tcl 9.1 it goes to the start of the next word.}
    binding <Meta-Key-d> {Deletes the text from the insert cursor to the place of Meta-f, on Linux.}
    binding <Meta-Key-BackSpace> {Deletes the text from the start of the word before the insert cursor to the cursor, on Linux. Meta-Delete does the same.}
    binding <Button-1> {Places the insert cursor at the pointer, clears the selection, and gives the widget the focus.}
    binding <B1-Motion> {Selects the text from the place of the press to the pointer, and scrolls the text when the pointer is past an end.}
    binding <Shift-Button-1> {The selection grows or shrinks to the pointer.}
    binding <Double-Button-1> {Selects the word under the pointer.}
    binding <Triple-Button-1> {Selects all of the text.}
    binding <Shift-MouseWheel> {Scrolls the text to the left or to the right.}
    binding <FocusIn> {The insert cursor shows and blinks.}
    binding <FocusOut> {The insert cursor goes.}
    binding <Control-Key-c> {Sends `<<Copy>>`.}
    binding <Control-Key-x> {Sends `<<Cut>>`.}
    binding <Control-Key-v> {Sends `<<Paste>>`.}
    binding <Control-Key-z> {Sends `<<Undo>>`.}
    binding <Control-Key-y> {Sends `<<Redo>>`. Control-Shift-z does the same.}
    binding <Control-Key-slash> {Sends `<<SelectAll>>`.}
    binding <Control-Key-backslash> {Sends `<<SelectNone>>`.}
    event <<Copy>> {Puts the selected text on the clipboard. With `-show`, the clipboard gets no text.}
    event <<Cut>> {Puts the selected text on the clipboard and deletes it.}
    event <<Paste>> {Inserts the text of the clipboard at the insert cursor, in place of the selection.}
    event <<TraverseIn>> {Comes after the Tab key moves the focus to the widget. Selects all of the text and moves the insert cursor to the end.}
    event <<Clear>> {Deletes the selected text.}
    event <<Undo>> {Undoes the last edit.}
    event <<Redo>> {Makes the last edit that `<<Undo>>` undid again.}
    event <<SelectAll>> {Selects all of the text. `event generate .e <<SelectAll>>` sends it.}
    event <<SelectNone>> {Clears the selection.}
    example {
        entry .name
        .name insert 0 "Main Street"
        .name get
    } {Main Street}
    example {
        set city Paris
        entry .city -textvariable city
        .city insert end ", France"
        set city
    } {Paris, France} -note {A change of the text changes the variable.}
    example {winfo class [entry .go]} Entry
    error {entry .x -foo b} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        entry .twice
        entry .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {entry .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {entry} {wrong # args: should be "entry pathName ?-option value ...?"} {TCL WRONGARGS}
    option -background {
        look {#fde68a #bfdbfe} -with {-textvariable ::ref::name}
        value COLOR
        type color
        default {#ffffff}
        dbname background
        dbclass Background
        summary {The background color of the entry.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            entry .background -background {#336699}
            .background cget -background
        } {#336699}
        error {entry .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        look {0 1 4} -with {-textvariable ::ref::name -relief solid}
        value DISTANCE
        type {screen distance}
        default 1
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the entry.}
        description {
            The width of the border around the entry. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            entry .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {entry .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {entry .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default xterm
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the entry.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            entry .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {entry .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -disabledbackground {
        look {#fde68a} -with {-textvariable ::ref::name -state disabled}
        value COLOR
        type color
        default {#d9d9d9}
        dbname disabledBackground
        dbclass DisabledBackground
        summary {The background color while the state is disabled.}
        description {
            The color behind the text while `-state` is `disabled`. With no value from the script, the theme gives the color.
        }
        example {
            entry .disabledbackground -disabledbackground {#336699}
            .disabledbackground cget -disabledbackground
        } {#336699}
        error {entry .disabledbackground2 -disabledbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -disabledforeground {
        look {#b91c1c} -with {-textvariable ::ref::name -state disabled}
        value COLOR
        type color
        default {#a3a3a3}
        dbname disabledForeground
        dbclass DisabledForeground
        summary {The text color while the state is disabled.}
        description {
            The color of the text while `-state` is `disabled`.
        }
        example {
            entry .disabledforeground -disabledforeground {#336699}
            .disabledforeground cget -disabledforeground
        } {#336699}
        error {entry .disabledforeground2 -disabledforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -exportselection {
        value BOOLEAN
        type boolean
        default 1
        dbname exportSelection
        dbclass ExportSelection
        summary {Whether the selection of the entry is also the selection of the application.}
        description {
            In Tk, a true value makes a selection in the entry the `PRIMARY` selection, and `selection get` gives it. ztk stores the value with no effect: the selection of the entry is not the `PRIMARY` selection.
        }
        example {
            entry .exportselection -exportselection 0
            .exportselection cget -exportselection
        } 0
        error {entry .exportselection2 -exportselection maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-textvariable ::ref::name}
        value FONT
        type font
        default TkTextFont
        dbname font
        dbclass Font
        summary {The font of the text.}
        description {
            A font name, such as `TkDefaultFont`, or a font description, such as `{Helvetica 12 bold}`. A family that does not exist falls back to a font of the system.
        }
        example {
            entry .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {entry .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {entry .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -foreground {
        look {#b91c1c #2563eb} -with {-textvariable ::ref::name}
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
            entry .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {entry .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the entry has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the entry does not have the focus. ztk stores the value with no effect.
        }
        example {
            entry .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {entry .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the entry has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the entry has the focus. ztk stores the value with no effect.
        }
        example {
            entry .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {entry .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 1
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the entry that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            entry .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {entry .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {entry .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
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
            entry .insertbackground -insertbackground {#336699}
            .insertbackground cget -insertbackground
        } {#336699}
        error {entry .insertbackground2 -insertbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -insertborderwidth {
        value DISTANCE
        type {screen distance}
        default 0
        dbname insertBorderWidth
        dbclass BorderWidth
        summary {The width of the border of the insertion cursor.}
        description {
            In Tk, the insertion cursor can have a 3-D border of this width. ztk stores the value with no effect, and `cget` gives the value of the script.
        }
        example {
            entry .insertborderwidth -insertborderwidth 4
            .insertborderwidth cget -insertborderwidth
        } 4
        error {entry .insertborderwidth2 -insertborderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {entry .insertborderwidth2 -insertborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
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
            entry .insertofftime -insertofftime 5
            .insertofftime cget -insertofftime
        } 5
        error {entry .insertofftime2 -insertofftime x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {entry .insertofftime2 -insertofftime x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -insertontime {
        value N
        type integer
        default 600
        dbname insertOnTime
        dbclass OnTime
        summary {The time in milliseconds that the insertion cursor shows in each blink.}
        description {
            The cursor blinks only while the entry has the focus and `-insertofftime` is more than 0.
        }
        example {
            entry .insertontime -insertontime 5
            .insertontime cget -insertontime
        } 5
        error {entry .insertontime2 -insertontime x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {entry .insertontime2 -insertontime x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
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
            entry .insertwidth -insertwidth 4
            .insertwidth cget -insertwidth
        } 4
        error {entry .insertwidth2 -insertwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {entry .insertwidth2 -insertwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -invalidcommand {
        value SCRIPT
        type script
        default {}
        dbname invalidCommand
        dbclass InvalidCommand
        summary {A script that runs when `-validatecommand` gives false.}
        description {
            The script runs after the validation rejects a change. It has the same `%` substitutions as `-validatecommand`. `-invcmd` is the same option.
        }
        example {
            entry .invalidcommand -validate key -vcmd {string is digit %P} -invcmd {set ::bad %S}
            .invalidcommand insert 0 x
            set bad
        } x
        noerrors {ztk stores each script with no check.}
    }
    option -justify {
        value SIDE
        type justification
        default left
        dbname justify
        dbclass Justify
        summary {The place of the text in an entry wider than the text.}
        description {
            The place of the text in an entry wider than the text: at the left side, in the middle, or at the right side.
        }
        values {left right center}
        example {
            entry .justify -justify right
            .justify cget -justify
        } right
        error {entry .justify2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle}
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
            entry .locale -locale ABC_de.utf8
            .locale cget -locale
        } abc_DE
        error {entry .locale2 -locale x} {Invalid locale} NONE -tcl 9.1
    }
    option -readonlybackground {
        look {#fde68a} -with {-textvariable ::ref::name -state readonly}
        value COLOR
        type color
        default {#d9d9d9}
        dbname readonlyBackground
        dbclass ReadonlyBackground
        summary {The background color while the state is readonly.}
        description {
            The color behind the text while `-state` is `readonly`. With no value from the script, the theme gives the color.
        }
        example {
            entry .readonlybackground -readonlybackground {#336699}
            .readonlybackground cget -readonlybackground
        } {#336699}
        error {entry .readonlybackground2 -readonlybackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -relief {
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
            entry .relief -relief groove
            .relief cget -relief
        } groove
        error {entry .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -selectbackground {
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
            entry .selectbackground -selectbackground {#336699}
            .selectbackground cget -selectbackground
        } {#336699}
        error {entry .selectbackground2 -selectbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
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
            entry .selectborderwidth -selectborderwidth 4
            .selectborderwidth cget -selectborderwidth
        } 4
        error {entry .selectborderwidth2 -selectborderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {entry .selectborderwidth2 -selectborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -selectforeground {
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
            entry .selectforeground -selectforeground {#336699}
            .selectforeground cget -selectforeground
        } {#336699}
        error {entry .selectforeground2 -selectforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -show {
        look {{} *} -with {-textvariable ::ref::name}
        value CHAR
        type string
        default {}
        dbname show
        dbclass Show
        summary {A character to show in place of each character of the text, for a password.}
        description {
            With a value, the entry shows its first character once for each character of the text. `get` still gives the real text. An empty value shows the text.
        }
        example {
            entry .show -show *
            .show insert 0 secret
            .show get
        } secret
        noerrors {Each string is a valid value.}
    }
    option -state {
        look {normal disabled} -with {-textvariable ::ref::name}
        value STATE
        type state
        default normal
        dbname state
        dbclass State
        summary {Whether the user and a script can edit the text.}
        description {
            `normal` allows edits. `readonly` shows the text, allows a selection, and blocks each edit, also an edit of `insert` and `delete`. `disabled` blocks the edits and the selection, and draws the text with `-disabledforeground`.
        }
        values {disabled normal readonly}
        example {
            entry .state -state readonly
            .state insert 0 abc
            .state get
        } {} -note {A readonly entry keeps its text.}
        error {entry .state2 -state busy} {bad state "busy": must be disabled, normal, or readonly} {TCL LOOKUP INDEX state busy}
    }
    option -takefocus {
        value TEXT
        type string
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the entry.}
        description {
            `1` puts the entry in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            entry .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -textvariable {
        value VAR
        type {variable name}
        default {}
        dbname textVariable
        dbclass Variable
        summary {A global variable whose value is the text of the entry.}
        description {
            The entry shows the value of the global variable VAR, and changes its text when the variable changes. A change of the text sets the variable. Each `configure` of an entry reads the variable again, as in Tk, so a write that the entry ignored during its `-validatecommand` shows then.
        }
        example {
            set user ada
            entry .textvariable -textvariable user
            .textvariable get
        } ada
        example {
            entry .textvariable2 -textvariable note
            .textvariable2 insert 0 hi
            set note
        } hi
        noerrors {Each name is a valid variable name.}
    }
    option -validate {
        value WORD
        type validate
        default none
        dbname validate
        dbclass Validate
        summary {When the entry runs `-validatecommand`.}
        description {
            `none` runs no validation. `key` runs it at each change by the keyboard, `focus`, `focusin`, and `focusout` at a change of the focus, and `all` at each of these. An error in the script, or a script that changes the text, sets the mode to `none`.
        }
        values {all key focus focusin focusout none}
        example {
            entry .validate -validate key -vcmd {string is digit %P}
            .validate insert 0 42
            .validate insert end x
            .validate get
        } 42 -note {The script rejects the x.}
        error {entry .validate2 -validate bogus} {bad validate "bogus": must be all, key, focus, focusin, focusout, or none} {TCL LOOKUP INDEX validate bogus}
    }
    option -validatecommand {
        value SCRIPT
        type script
        default {}
        dbname validateCommand
        dbclass ValidateCommand
        summary {A script that checks a change of the text.}
        description {
            The script gives a boolean. A false result rejects the change, and the entry keeps its old text. Before the run, `%d`, `%i`, `%P`, `%s`, `%S`, `%v`, `%V`, and `%W` in the script change to facts of the change. `-vcmd` is the same option.
        }
        example {
            entry .validatecommand -validate key -validatecommand {expr {[string length %P] <= 3}}
            .validatecommand insert 0 abcd
            .validatecommand get
        } {} -note {The text of four characters is too long.}
        noerrors {ztk stores each script with no check. An error of the script sets `-validate` to `none`.}
    }
    option -width {
        look {8 20 30} -with {-textvariable ::ref::name}
        value CHARS
        type integer
        default 20
        dbname width
        dbclass Width
        summary {The width of the entry in average characters of the font.}
        description {
            The entry asks for room for this count of characters. 0 or less makes the entry as wide as its text.
        }
        example {
            entry .width -width 5
            .width cget -width
        } 5
        error {entry .width2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {entry .width2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -xscrollcommand {
        value SCRIPT
        type script
        default {}
        dbname xScrollCommand
        dbclass ScrollCommand
        summary {A command prefix that the entry calls when its horizontal view changes.}
        description {
            The entry calls the prefix with two fractions, the first and the last visible part of the content, from 0 to 1. The usual value is `{.sb set}` for a scrollbar `.sb`.
        }
        example {
            entry .xscrollcommand -xscrollcommand {set ::done 1}
            .xscrollcommand cget -xscrollcommand
        } {set ::done 1}
        noerrors {ztk stores each script with no check. An error of the script shows at the time of the call.}
    }
    option -placeholder {
        look {{} {Your name}} -with {-textvariable ::ref::empty}
        value TEXT
        type string
        default {}
        dbname placeHolder
        dbclass PlaceHolder
        summary {A hint text that the entry shows while it is empty.}
        description {
            The entry shows the text in the color of `-placeholderforeground` while it has no text. The hint is not part of the value. This option is an addition of ztk.
        }
        example {
            entry .placeholder -placeholder Search
            list [.placeholder cget -placeholder] [.placeholder get]
        } {Search {}} -note {The hint is not part of the text.}
        noerrors {Each string is a valid hint.}
    }
    option -placeholderforeground {
        look {#b91c1c} -with {-textvariable ::ref::empty -placeholder {Your name}}
        value COLOR
        type color
        default {#b3b3b3}
        dbname placeholderForeground
        dbclass PlaceholderForeground
        summary {The color of the hint text of `-placeholder`.}
        description {
            An empty value uses a gray of the theme. This option is an addition of ztk.
        }
        example {
            entry .placeholderforeground -placeholderforeground {#336699}
            .placeholderforeground cget -placeholderforeground
        } {#336699}
        error {entry .placeholderforeground2 -placeholderforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }

    option -autocorrect {
        value BOOLEAN
        type boolean
        default 0
        dbname autoCorrect
        dbclass AutoCorrect
        summary {Replaces a word with the correction of the system when a separator ends it.}
        description {
            With 1, a space or one of `. , ; : ! ?` that the user types right after a word replaces the word with the automatic correction of the spell check of the system, when the system gives one that differs. The replace and the typed character are one undo step. An entry with `-show` gets no correction. The default is 0, as the option rewrites what the user types, and the option database can turn it on: `option add *Entry.autoCorrect 1`. The option acts on macOS, where the system has a correction; on another platform it has no effect yet. This option is an addition of ztk.
        }
        example {
            entry .autocorrect -autocorrect 1
            .autocorrect cget -autocorrect
        } {1}
        error {entry .autocorrect2 -autocorrect maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -spellcheck {
        value BOOLEAN
        type boolean
        default 0
        dbname spellCheck
        dbclass SpellCheck
        summary {Underlines the misspelled words with the spell check of the system.}
        description {
            With 1, the entry draws a wavy line under each word that the spell check of the system does not know, in the color `spelling-error` of the theme, and the text menu offers the suggestions for the word: with Add to dictionary and Ignore in the Windows look, and with Ignore Spelling and Learn Spelling in the macOS look. A disabled or readonly entry, or an entry with `-show` gets no check. The check runs on the visible text after a pause of 300 ms in the typing. The default is 0, as a entry often holds names or code, and the option database can turn it on: `option add *Entry.spellCheck 1`. Windows and macOS have the spell check of the system; on another platform the option has no effect yet. This option is an addition of ztk.
        }
        example {
            entry .spellcheck -spellcheck 1
            .spellcheck cget -spellcheck
        } {1}
        error {entry .spellcheck2 -spellcheck maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -spelllanguage {
        value LANGUAGE
        type string
        default {}
        dbname spellLanguage
        dbclass SpellLanguage
        summary {The language of the spell check, such as `en-US` or `fr-FR`.}
        description {
            A language tag of BCP 47. Empty: the language of the user. A language with no dictionary on the system gives no underline. A change clears the words that the entry checked. This option is an addition of ztk.
        }
        example {
            entry .spelllanguage -spelllanguage de-DE
            .spelllanguage cget -spelllanguage
        } {de-DE}
        noerrors {Each string is a valid language: a tag with no dictionary gives no check.}
    }
    subcommand bbox {
        synopsis {PATHNAME bbox INDEX}
        summary {Gives the box of the character at INDEX.}
        description {
            Gives four integers: the x and the y of the top left corner of the character, its width, and its height, in pixels from the corner of the entry. The values depend on the font and on the scroll position.
        }
        returns {A list of four integers.}
        see {{entry index}}
        example {
            entry .bb
            .bb insert 0 abc
            llength [.bb bbox 1]
        } 4
        error {entry .bb2; .bb2 bbox foo} {bad entry index "foo"} {TK ENTRY BAD_INDEX}
        error {entry .bb3; .bb3 bbox} {wrong # args: should be ".bb3 bbox index"} {TCL WRONGARGS}
    }

    subcommand delete {
        synopsis {PATHNAME delete FIRST ?LAST?}
        summary {Deletes the characters from FIRST up to LAST.}
        description {
            Deletes the characters from the index FIRST up to the character before the index LAST. With no LAST, deletes the one character at FIRST. When LAST is not after FIRST, the text stays the same. An entry with `-state` `disabled` or `readonly` keeps its text.
        }
        returns {An empty string.}
        see {{entry insert} {entry get}}
        example {
            entry .de
            .de insert 0 "hello world"
            .de delete 0 6
            .de get
        } world
        example {
            entry .de2
            .de2 insert 0 abc
            .de2 delete 1
            .de2 get
        } ac
        error {entry .de3; .de3 delete} {wrong # args: should be ".de3 delete firstIndex ?lastIndex?"} {TCL WRONGARGS}
        error {entry .de4; .de4 delete foo} {bad entry index "foo"} {TK ENTRY BAD_INDEX}
    }

    subcommand get {
        synopsis {PATHNAME get}
        summary {Gives the text of the entry.}
        description {
            Gives the full text. With `-show`, the result is the real text and not the characters on the screen.
        }
        returns {The text of the entry.}
        see {{entry insert}}
        example {
            entry .ge -show *
            .ge insert 0 secret
            .ge get
        } secret
        error {entry .ge2; .ge2 get x} {wrong # args: should be ".ge2 get"} {TCL WRONGARGS}
    }

    subcommand icursor {
        synopsis {PATHNAME icursor INDEX}
        summary {Moves the insertion cursor to INDEX.}
        description {
            Puts the insertion cursor before the character at INDEX. The index `insert` then gives that place, and the next typed character goes there.
        }
        returns {An empty string.}
        see {{entry index}}
        example {
            entry .ic
            .ic insert 0 abcdef
            .ic icursor 2
            .ic index insert
        } 2
        error {entry .ic2; .ic2 icursor} {wrong # args: should be ".ic2 icursor pos"} {TCL WRONGARGS}
        error {entry .ic3; .ic3 icursor foo} {bad entry index "foo"} {TK ENTRY BAD_INDEX}
    }

    subcommand index {
        synopsis {PATHNAME index INDEX}
        summary {Gives the number of the place that INDEX names.}
        description {
            Changes an index of any form to a number from 0. A number past the end gives the length of the text.
        }
        returns {An integer.}
        see {{entry icursor}}
        example {
            entry .ix
            .ix insert 0 hello
            .ix index end
        } 5
        example {
            entry .ix2
            .ix2 insert 0 hello
            .ix2 index 99
        } 5
        error {entry .ix3; .ix3 index foo} {bad entry index "foo"} {TK ENTRY BAD_INDEX}
        error {entry .ix4; .ix4 index sel.first} {selection isn't in widget .ix4} {TK ENTRY NO_SELECTION}
        error {entry .ix5; .ix5 index} {wrong # args: should be ".ix5 index string"} {TCL WRONGARGS}
    }

    subcommand insert {
        synopsis {PATHNAME insert INDEX TEXT}
        summary {Inserts TEXT before the character at INDEX.}
        description {
            Puts TEXT into the entry before INDEX. With `-validate`, the validation runs first and can reject the change. An entry with `-state` `disabled` or `readonly` keeps its text.
        }
        returns {An empty string.}
        see {{entry delete} {entry get}}
        example {
            entry .in
            .in insert 0 world
            .in insert 0 "hello "
            .in get
        } {hello world}
        example {
            entry .in2 -state readonly
            .in2 insert 0 abc
            .in2 get
        } {} -note {A readonly entry keeps its text.}
        error {entry .in3; .in3 insert} {wrong # args: should be ".in3 insert index text"} {TCL WRONGARGS}
        error {entry .in4; .in4 insert foo x} {bad entry index "foo"} {TK ENTRY BAD_INDEX}
    }

    subcommand scan {
        synopsis {PATHNAME scan mark X}
        synopsis {PATHNAME scan dragto X}
        summary {Scrolls the entry by a drag of the mouse.}
        description {
            `scan mark` keeps the x coordinate X and the current view. `scan dragto` then scrolls the view by 10 times the distance from that mark to X. The bindings of the middle button use it.
        }
        returns {An empty string.}
        see {{entry xview}}
        example {
            entry .sc
            .sc scan mark 0
            .sc scan dragto 10
        } {}
        error {entry .sc2; .sc2 scan bogus 1} {bad scan option "bogus": must be mark or dragto} {TCL LOOKUP INDEX {scan option} bogus} -tcl 8.6
        error {entry .sc2; .sc2 scan bogus 1} {bad scan option "bogus": must be dragto or mark} {TCL LOOKUP INDEX {scan option} bogus} -tcl 9.1
        error {entry .sc3; .sc3 scan mark} {wrong # args: should be ".sc3 scan mark|dragto x"} {TCL WRONGARGS}
    }

    subcommand selection {
        synopsis {PATHNAME selection adjust INDEX}
        synopsis {PATHNAME selection clear}
        synopsis {PATHNAME selection from INDEX}
        synopsis {PATHNAME selection present}
        synopsis {PATHNAME selection range START END}
        synopsis {PATHNAME selection to INDEX}
        summary {Reads or changes the selected text of the entry.}
        description {
            Each form works on the selection of the entry:

            - `adjust`: moves the end of the selection that is nearer to INDEX to INDEX, and makes the other end the anchor.
            - `clear`: removes the selection.
            - `from`: sets the anchor at INDEX.
            - `present`: gives 1 when the entry has a selection, and 0 when it has none.
            - `range`: selects the characters from START up to the character before END.
            - `to`: selects the characters between the anchor and INDEX.
        }
        returns {1 or 0 for `present`, and an empty string for the other forms.}
        see {{entry index} {entry get}}
        example {
            entry .se
            .se insert 0 abcdef
            .se selection range 1 3
            list [.se index sel.first] [.se index sel.last]
        } {1 3}
        example {
            entry .se2
            .se2 insert 0 abcdef
            .se2 selection from 2
            .se2 selection to 4
            .se2 selection present
        } 1
        example {
            entry .se3
            .se3 insert 0 abcdef
            .se3 selection range 0 2
            .se3 selection clear
            .se3 selection present
        } 0
        error {entry .se4; .se4 selection bogus} {bad selection option "bogus": must be adjust, clear, from, present, range, or to} {TCL LOOKUP INDEX {selection option} bogus}
    }

    subcommand validate {
        synopsis {PATHNAME validate}
        summary {Runs the script of `-validatecommand` now.}
        description {
            Runs the validation with the current text, with `%V` set to `forced`, for each mode of `-validate` other than `none`. A false result of the script runs `-invalidcommand`.
        }
        returns {1 when the text is valid or no validation runs, and 0 when the script gives false.}
        see {{entry insert}}
        example {
            entry .va -validate all -vcmd {string is digit %P}
            .va validate
        } 1
        example {
            entry .va2
            .va2 insert 0 abc
            .va2 configure -validate all -vcmd {string is digit %P}
            .va2 validate
        } 0
        error {entry .va3; .va3 validate x} {wrong # args: should be ".va3 validate"} {TCL WRONGARGS}
    }

    subcommand xview {
        synopsis {PATHNAME xview}
        synopsis {PATHNAME xview INDEX}
        synopsis {PATHNAME xview moveto FRACTION}
        synopsis {PATHNAME xview scroll N WHAT}
        summary {Reads or changes the horizontal view of a text longer than the entry.}
        description {
            With no argument, gives two fractions: the first and the last visible part of the text, from 0 to 1. With INDEX, shows that character at the left side. `moveto` shows the text from FRACTION. `scroll` moves the view by N `units` (characters), N `pages` (widths of the entry), or N `pixels`. A scrollbar calls these forms with its `-command`.
        }
        returns {Two fractions with no argument, else an empty string.}
        see {scrollbar {entry scan}}
        example {
            entry .xv
            .xv xview
        } {0.0 1.0} -note {An empty entry shows all of its text.}
        example {
            entry .xv2
            .xv2 xview moveto 0.5
        } {}
        error {entry .xv3; .xv3 xview bogus} {bad entry index "bogus"} {TK ENTRY BAD_INDEX}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the entry.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{entry configure}}
        example {
            entry .cg -width 12
            .cg cget -width
        } 12
        error {entry .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {entry .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure -all}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the entry.}
        description {
            With no argument, gives a list with an entry for each option of Tk, in the order of Tk. `-all` gives the options of ztk too: `-placeholder`, `-placeholderforeground`, `-spellcheck`, `-spelllanguage`, and `-autocorrect`. With one OPTION, gives its entry, also for an option of ztk: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{entry cget}}
        example {
            entry .cf -width 12
            .cf configure -width
        } {-width width Width 20 12}
        example {
            entry .cf2
            llength [.cf2 configure]
        } 36 -tcl 8.6
        example {
            entry .cf9
            llength [.cf9 configure]
        } 39 -tcl 9.1
        example {
            entry .cfa
            llength [.cfa configure -all]
        } 41 -tcl 8.6
        example {
            entry .cfb
            llength [.cfb configure -all]
        } 42 -tcl 9.1
        error {entry .cf3; .cf3 configure -width 5 -font} {value for "-font" missing} {TK VALUE_MISSING}
        error {entry .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
