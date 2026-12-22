# The widget reference: spinbox. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command spinbox {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {spinbox PATHNAME ?OPTION VALUE ...?}
    summary {Makes a spinbox: an entry with two arrows that step its value.}
    description {
        Makes a spinbox widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A spinbox is an entry with an up arrow and a down arrow. The arrows step a number from `-from` to `-to` by `-increment`, or step through the elements of `-values`. The user can also type a value.

        The parent of PATHNAME must exist, and PATHNAME must not. A spinbox is a `Spinbox` in CSS and for the option database, and `ztk::class` gives it a style class for a stylesheet.

        The commands of the text, such as `insert`, `delete`, `index`, and `selection`, are the commands of [`entry`](reference/entry/), with the same forms of an index. A change of the text from a script runs the validation of `-validate`.
    }
    returns {PATHNAME.}
    difference {The errors of `identify`, `invoke`, `selection element`, `set`, `-format`, and `-from` have the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TCL LOOKUP INDEX element bogus` or `TCL WRONGARGS`.}
    difference {`-activebackground`, `-buttoncursor`, `-exportselection`, `-insertborderwidth`, and `-selectborderwidth` are stored with no effect. The theme gives the look of the arrows, apart from `-buttonbackground`, `-buttonuprelief`, and `-buttondownrelief` of the script.}
    difference {The selection of a spinbox is not the `PRIMARY` selection, so `selection get` gives an error.}
    difference {`-placeholder` and `-placeholderforeground` are additions of ztk. Tk 8.6.16 has no such options.}
    see {entry scale scrollbar {spinbox invoke} {spinbox configure}}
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
    event <<SelectAll>> {Selects all of the text. `event generate .s <<SelectAll>>` sends it.}
    event <<SelectNone>> {Clears the selection.}
    binding <Key-Up> {Runs `invoke buttonup`: the next value of `-values`, or the value plus `-increment`, and then the `-command` script.}
    binding <Key-Down> {Runs `invoke buttondown`: the value before in `-values`, or the value minus `-increment`, and then the `-command` script.}
    event <<PrevLine>> {The same as the Up key.}
    event <<NextLine>> {The same as the Down key.}
    example {
        spinbox .copies -from 1 -to 99
        .copies invoke buttonup
        .copies get
    } 2
    example {
        spinbox .size -values {Small Medium Large}
        .size invoke buttonup
        .size get
    } Medium
    example {winfo class [spinbox .go]} Spinbox
    error {spinbox .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        spinbox .twice
        spinbox .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {spinbox .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {spinbox} {wrong # args: should be "spinbox pathName ?-option value ...?"} {TCL WRONGARGS}
    option -activebackground {
        value COLOR
        type color
        default {#ececec}
        dbname activeBackground
        dbclass Background
        summary {The background color of an arrow while the pointer is over it.}
        description {
            In Tk, the arrow under the pointer has this color. ztk stores the value with no effect: the theme gives the color of the arrows.
        }
        example {
            spinbox .activebackground -activebackground {#336699}
            .activebackground cget -activebackground
        } {#336699}
        error {spinbox .activebackground2 -activebackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-textvariable ::ref::name}
        value COLOR
        type color
        default {#ffffff}
        dbname background
        dbclass Background
        summary {The background color of the spinbox.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            spinbox .background -background {#336699}
            .background cget -background
        } {#336699}
        error {spinbox .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        look {0 1 4} -with {-textvariable ::ref::name -relief solid}
        value DISTANCE
        type {screen distance}
        default 1
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the spinbox.}
        description {
            The width of the border around the spinbox. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            spinbox .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {spinbox .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {spinbox .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -buttonbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname buttonBackground
        dbclass Background
        summary {The background color of the arrows.}
        description {
            In Tk, the two arrows have this color. ztk stores the value with no effect.
        }
        example {
            spinbox .buttonbackground -buttonbackground {#336699}
            .buttonbackground cget -buttonbackground
        } {#336699}
        error {spinbox .buttonbackground2 -buttonbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -buttoncursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname buttonCursor
        dbclass Cursor
        summary {The shape of the pointer over the arrows.}
        description {
            In Tk, the pointer has this shape over the arrows. ztk stores the value with no effect.
        }
        example {
            spinbox .buttoncursor -buttoncursor hand2
            .buttoncursor cget -buttoncursor
        } hand2
        noerrors {ztk stores each value with no check. Tk 8.6.16 gives an error for a name that is not a cursor.}
    }
    option -buttondownrelief {
        value RELIEF
        type relief
        default raised
        dbname buttonDownRelief
        dbclass Relief
        summary {The relief of the down arrow.}
        description {
            In Tk, the down arrow has this 3-D look. ztk stores the value with no effect.
        }
        values {flat groove raised ridge solid sunken}
        example {
            spinbox .buttondownrelief -buttondownrelief groove
            .buttondownrelief cget -buttondownrelief
        } groove
        error {spinbox .buttondownrelief2 -buttondownrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -buttonuprelief {
        value RELIEF
        type relief
        default raised
        dbname buttonUpRelief
        dbclass Relief
        summary {The relief of the up arrow.}
        description {
            In Tk, the up arrow has this 3-D look. ztk stores the value with no effect.
        }
        values {flat groove raised ridge solid sunken}
        example {
            spinbox .buttonuprelief -buttonuprelief groove
            .buttonuprelief cget -buttonuprelief
        } groove
        error {spinbox .buttonuprelief2 -buttonuprelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -command {
        value SCRIPT
        type script
        default {}
        dbname command
        dbclass Command
        summary {A script that runs when the user or `invoke` steps the value.}
        description {
            Before the run, `%W` in the script changes to the path name, `%s` to the new text, and `%d` to `up` or `down`. A change of `set`, of the text, or of the variable runs no script.
        }
        example {
            spinbox .command -to 5 -command {set ::step [list %s %d]}
            .command invoke buttonup
            set step
        } {1 up}
        noerrors {ztk stores each script with no check.}
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default xterm
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the spinbox.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            spinbox .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {spinbox .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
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
            spinbox .disabledbackground -disabledbackground {#336699}
            .disabledbackground cget -disabledbackground
        } {#336699}
        error {spinbox .disabledbackground2 -disabledbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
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
            spinbox .disabledforeground -disabledforeground {#336699}
            .disabledforeground cget -disabledforeground
        } {#336699}
        error {spinbox .disabledforeground2 -disabledforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -exportselection {
        value BOOLEAN
        type boolean
        default 1
        dbname exportSelection
        dbclass ExportSelection
        summary {Whether the selection of the spinbox is also the selection of the application.}
        description {
            In Tk, a true value makes a selection in the spinbox the `PRIMARY` selection, and `selection get` gives it. ztk stores the value with no effect: the selection of the spinbox is not the `PRIMARY` selection.
        }
        example {
            spinbox .exportselection -exportselection 0
            .exportselection cget -exportselection
        } 0
        error {spinbox .exportselection2 -exportselection maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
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
            spinbox .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {spinbox .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {spinbox .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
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
            spinbox .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {spinbox .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -format {
        value FORMAT
        type string
        default {}
        dbname format
        dbclass Format
        summary {The format of a number that the arrows make.}
        description {
            A format of `format` with one `%f`, such as `%.2f` or `%5.1f`, with the flags `-`, `+`, a space, `0`, or `#` allowed after the `%`. An empty value uses the fewest digits that show `-increment`. A new format shows a number in the spinbox in that format, as in Tk.
        }
        example {
            spinbox .format -from 0 -to 1 -increment 0.25 -format %.2f
            .format invoke buttonup
            .format get
        } 0.25
        error {spinbox .format2 -format %q} {bad spinbox format specifier "%q"} {TK SPINBOX FORMAT_SANITY}
    }
    option -from {
        look {0 10} -with {-to 100}
        value NUMBER
        type number
        default 0
        dbname from
        dbclass From
        summary {The lowest value of the range of numbers.}
        description {
            With no `-values`, the arrows step a number from `-from` to `-to`. `-to` must not be less than `-from`. In Tcl 9.1 mode, a `-from` above `-to` swaps the two values, as in Tk 9.
        }
        example {
            spinbox .from -from 1 -to 10
            .from get
        } 1 -note {The spinbox starts at `-from`.}
        error {spinbox .from2 -from x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
        error {spinbox .from3 -from 5 -to 1} {-to value must be greater than -from value} {TK SPINBOX RANGE_SANITY} -tcl 8.6
        example {
            spinbox .from4 -from 5 -to 1
            list [.from4 cget -from] [.from4 cget -to]
        } {1.0 5.0} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the spinbox has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the spinbox does not have the focus. ztk stores the value with no effect.
        }
        example {
            spinbox .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {spinbox .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the spinbox has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the spinbox has the focus. ztk stores the value with no effect.
        }
        example {
            spinbox .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {spinbox .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 1
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the spinbox that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            spinbox .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {spinbox .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {spinbox .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -increment {
        value NUMBER
        type number
        default 1
        dbname increment
        dbclass Increment
        summary {The step of the arrows.}
        description {
            Each press of an arrow adds or subtracts this number.
        }
        example {
            spinbox .increment -increment 2.5
            .increment cget -increment
        } 2.5
        error {spinbox .increment2 -increment x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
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
            spinbox .insertbackground -insertbackground {#336699}
            .insertbackground cget -insertbackground
        } {#336699}
        error {spinbox .insertbackground2 -insertbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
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
            spinbox .insertborderwidth -insertborderwidth 4
            .insertborderwidth cget -insertborderwidth
        } 4
        error {spinbox .insertborderwidth2 -insertborderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {spinbox .insertborderwidth2 -insertborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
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
            spinbox .insertofftime -insertofftime 5
            .insertofftime cget -insertofftime
        } 5
        error {spinbox .insertofftime2 -insertofftime x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {spinbox .insertofftime2 -insertofftime x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -insertontime {
        value N
        type integer
        default 600
        dbname insertOnTime
        dbclass OnTime
        summary {The time in milliseconds that the insertion cursor shows in each blink.}
        description {
            The cursor blinks only while the spinbox has the focus and `-insertofftime` is more than 0.
        }
        example {
            spinbox .insertontime -insertontime 5
            .insertontime cget -insertontime
        } 5
        error {spinbox .insertontime2 -insertontime x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {spinbox .insertontime2 -insertontime x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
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
            spinbox .insertwidth -insertwidth 4
            .insertwidth cget -insertwidth
        } 4
        error {spinbox .insertwidth2 -insertwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {spinbox .insertwidth2 -insertwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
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
            spinbox .invalidcommand -invalidcommand {set ::done 1}
            .invalidcommand cget -invalidcommand
        } {set ::done 1}
        noerrors {ztk stores each script with no check.}
    }
    option -justify {
        value SIDE
        type justification
        default left
        dbname justify
        dbclass Justify
        summary {The place of the text in a spinbox wider than the text.}
        description {
            The place of the text in the text field: at the left side, in the middle, or at the right side.
        }
        values {left right center}
        example {
            spinbox .justify -justify right
            .justify cget -justify
        } right
        error {spinbox .justify2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle}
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
            spinbox .locale -locale ABC_de.utf8
            .locale cget -locale
        } abc_DE
        error {spinbox .locale2 -locale x} {Invalid locale} NONE -tcl 9.1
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
            spinbox .relief -relief groove
            .relief cget -relief
        } groove
        error {spinbox .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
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
            spinbox .readonlybackground -readonlybackground {#336699}
            .readonlybackground cget -readonlybackground
        } {#336699}
        error {spinbox .readonlybackground2 -readonlybackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -repeatdelay {
        value N
        type integer
        default 400
        dbname repeatDelay
        dbclass RepeatDelay
        summary {The time in milliseconds before a held button starts to repeat.}
        description {
            A press that is held on an arrow repeats its step after this delay.
        }
        example {
            spinbox .repeatdelay -repeatdelay 5
            .repeatdelay cget -repeatdelay
        } 5
        error {spinbox .repeatdelay2 -repeatdelay x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {spinbox .repeatdelay2 -repeatdelay x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -repeatinterval {
        value N
        type integer
        default 100
        dbname repeatInterval
        dbclass RepeatInterval
        summary {The time in milliseconds between two repeats of a held button.}
        description {
            A held press on an arrow repeats its step at this interval after `-repeatdelay`.
        }
        example {
            spinbox .repeatinterval -repeatinterval 5
            .repeatinterval cget -repeatinterval
        } 5
        error {spinbox .repeatinterval2 -repeatinterval x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {spinbox .repeatinterval2 -repeatinterval x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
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
            spinbox .selectbackground -selectbackground {#336699}
            .selectbackground cget -selectbackground
        } {#336699}
        error {spinbox .selectbackground2 -selectbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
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
            spinbox .selectborderwidth -selectborderwidth 4
            .selectborderwidth cget -selectborderwidth
        } 4
        error {spinbox .selectborderwidth2 -selectborderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {spinbox .selectborderwidth2 -selectborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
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
            spinbox .selectforeground -selectforeground {#336699}
            .selectforeground cget -selectforeground
        } {#336699}
        error {spinbox .selectforeground2 -selectforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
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
            `normal` allows edits. `readonly` blocks the edits of the keyboard and of `insert` and `delete`, and the arrows and `invoke` still step the value. `disabled` blocks the edits and the arrows, and draws the text with `-disabledforeground`. `set` changes the text in each state.
        }
        values {disabled normal readonly}
        example {
            spinbox .state -to 9 -state readonly
            .state invoke buttonup
            .state get
        } 1 -note {The arrows of a readonly spinbox still work.}
        error {spinbox .state2 -state busy} {bad state "busy": must be disabled, normal, or readonly} {TCL LOOKUP INDEX state busy}
    }
    option -takefocus {
        value TEXT
        type string
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the spinbox.}
        description {
            `1` puts the spinbox in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            spinbox .takefocus -takefocus 1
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
        summary {A global variable whose value is the text of the spinbox.}
        description {
            The spinbox shows the value of the global variable VAR, and changes its text when the variable changes. A change of the text sets the variable.
        }
        example {
            set count 3
            spinbox .textvariable -to 9 -textvariable count
            .textvariable invoke buttonup
            set count
        } 4
        noerrors {Each name is a valid variable name.}
    }
    option -to {
        value NUMBER
        type number
        default 0
        dbname to
        dbclass To
        summary {The highest value of the range of numbers.}
        description {
            The up arrow stops at this value, unless `-wrap` is on.
        }
        example {
            spinbox .to -to 2
            .to set 2
            .to invoke buttonup
            .to get
        } 2
        error {spinbox .to2 -to x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -validate {
        value WORD
        type validate
        default none
        dbname validate
        dbclass Validate
        summary {When the spinbox runs `-validatecommand`.}
        description {
            `none` runs no validation. `key` runs it at each change by the keyboard, `focus`, `focusin`, and `focusout` at a change of the focus, and `all` at each of these. An error in the script, or a script that changes the text, sets the mode to `none`.
        }
        values {all key focus focusin focusout none}
        example {
            spinbox .validate -validate key -vcmd {string is digit %P}
            .validate insert 0 42
            .validate insert end x
            .validate get
        } 42 -note {The script rejects the x.}
        error {spinbox .validate2 -validate bogus} {bad validate "bogus": must be all, key, focus, focusin, focusout, or none} {TCL LOOKUP INDEX validate bogus}
    }
    option -validatecommand {
        value SCRIPT
        type script
        default {}
        dbname validateCommand
        dbclass ValidateCommand
        summary {A script that checks a change of the text.}
        description {
            The script gives a boolean. A false result rejects the change, and the spinbox keeps its old text. Before the run, `%d`, `%i`, `%P`, `%s`, `%S`, `%v`, `%V`, and `%W` in the script change to facts of the change. `-vcmd` is the same option.
        }
        example {
            spinbox .validatecommand -validatecommand {set ::done 1}
            .validatecommand cget -validatecommand
        } {set ::done 1}
        noerrors {ztk stores each script with no check. An error of the script sets `-validate` to `none`.}
    }
    option -values {
        look {{} {Small Medium Large}}
        value LIST
        type string
        default {}
        dbname values
        dbclass Values
        summary {A list of the values that the arrows step through.}
        description {
            With a list, the arrows step through its elements and `-from`, `-to`, and `-increment` have no effect. The spinbox starts with the first element.
        }
        example {
            spinbox .values -values {red green blue}
            .values invoke buttonup
            .values get
        } green
        error {spinbox .values2 -values {a {b}c}} {list element in braces followed by "c" instead of space} {TCL VALUE LIST JUNK}
    }
    option -width {
        look {8 20 30} -with {-textvariable ::ref::name}
        value CHARS
        type integer
        default 20
        dbname width
        dbclass Width
        summary {The width of the text field of the spinbox in average characters of the font.}
        description {
            The spinbox asks for room for this count of characters and for its arrows. 0 or less makes it as wide as its text.
        }
        example {
            spinbox .width -width 5
            .width cget -width
        } 5
        error {spinbox .width2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {spinbox .width2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -wrap {
        value BOOLEAN
        type boolean
        default 0
        dbname wrap
        dbclass Wrap
        summary {Whether the arrows go on from one end of the range to the other end.}
        description {
            With a true value, the up arrow at the last value goes to the first value, and the down arrow at the first value goes to the last value.
        }
        example {
            spinbox .wrap -values {a b c} -wrap 1
            .wrap invoke buttondown
            .wrap get
        } c
        error {spinbox .wrap2 -wrap maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -xscrollcommand {
        value SCRIPT
        type script
        default {}
        dbname xScrollCommand
        dbclass ScrollCommand
        summary {A command prefix that the spinbox calls when its horizontal view changes.}
        description {
            The spinbox calls the prefix with two fractions, the first and the last visible part of the content, from 0 to 1. The usual value is `{.sb set}` for a scrollbar `.sb`.
        }
        example {
            spinbox .xscrollcommand -xscrollcommand {set ::done 1}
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
        summary {A hint text that the spinbox shows while it is empty.}
        description {
            The spinbox shows the text in the color of `-placeholderforeground` while it has no text. The hint is not part of the value. This option is an addition of ztk.
        }
        example {
            spinbox .placeholder -placeholder Count
            list [.placeholder cget -placeholder] [.placeholder get]
        } {Count {}} -note {The hint is not part of the text.}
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
            spinbox .placeholderforeground -placeholderforeground #888888
            .placeholderforeground cget -placeholderforeground
        } {#888888}
        error {spinbox .placeholderforeground2 -placeholderforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }

    subcommand bbox {
        synopsis {PATHNAME bbox INDEX}
        summary {Gives the box of the character at INDEX.}
        description {
            Gives four integers: the x and the y of the top left corner of the character, its width, and its height, in pixels from the corner of the spinbox. The values depend on the font and on the scroll position.
        }
        returns {A list of four integers.}
        see {{spinbox index}}
        example {
            spinbox .bb
            .bb insert 0 abc
            llength [.bb bbox 1]
        } 4
        error {spinbox .bb2; .bb2 bbox foo} {bad spinbox index "foo"} {TK SPINBOX BAD_INDEX}
        error {spinbox .bb3; .bb3 bbox} {wrong # args: should be ".bb3 bbox index"} {TCL WRONGARGS}
    }

    subcommand delete {
        synopsis {PATHNAME delete FIRST ?LAST?}
        summary {Deletes the characters from FIRST up to LAST.}
        description {
            Deletes the characters from the index FIRST up to the character before the index LAST. With no LAST, deletes the one character at FIRST. When LAST is not after FIRST, the text stays the same. An spinbox with `-state` `disabled` or `readonly` keeps its text.
        }
        returns {An empty string.}
        see {{spinbox insert} {spinbox get}}
        example {
            spinbox .de
            .de insert 0 "hello world"
            .de delete 0 6
            .de get
        } world
        example {
            spinbox .de2
            .de2 insert 0 abc
            .de2 delete 1
            .de2 get
        } ac
        error {spinbox .de3; .de3 delete} {wrong # args: should be ".de3 delete firstIndex ?lastIndex?"} {TCL WRONGARGS}
        error {spinbox .de4; .de4 delete foo} {bad spinbox index "foo"} {TK SPINBOX BAD_INDEX}
    }

    subcommand get {
        synopsis {PATHNAME get}
        summary {Gives the text of the spinbox.}
        description {
            Gives the full text of the spinbox.
        }
        returns {The text of the spinbox.}
        see {{spinbox insert}}
        example {
            spinbox .ge -from 5 -to 10
            .ge get
        } 5
        error {spinbox .ge2; .ge2 get x} {wrong # args: should be ".ge2 get"} {TCL WRONGARGS}
    }

    subcommand icursor {
        synopsis {PATHNAME icursor INDEX}
        summary {Moves the insertion cursor to INDEX.}
        description {
            Puts the insertion cursor before the character at INDEX. The index `insert` then gives that place, and the next typed character goes there.
        }
        returns {An empty string.}
        see {{spinbox index}}
        example {
            spinbox .ic
            .ic insert 0 abcdef
            .ic icursor 2
            .ic index insert
        } 2
        error {spinbox .ic2; .ic2 icursor} {wrong # args: should be ".ic2 icursor pos"} {TCL WRONGARGS}
        error {spinbox .ic3; .ic3 icursor foo} {bad spinbox index "foo"} {TK SPINBOX BAD_INDEX}
    }

    subcommand identify {
        synopsis {PATHNAME identify X Y}
        summary {Gives the part of the spinbox at a point.}
        description {
            Gives `entry` for the text field, `buttonup` or `buttondown` for an arrow, or an empty string for a point on no part. X and Y are in pixels from the corner of the spinbox. The parts have their places only after `update`.
        }
        returns {`entry`, `buttonup`, `buttondown`, or an empty string.}
        see {{spinbox invoke}}
        example {
            spinbox .id -to 5
            pack .id
            update
            .id identify 5 5
        } entry
        error {spinbox .id2; .id2 identify 1} {wrong # args: should be ".id2 identify x y"} {TCL WRONGARGS}
    }

    subcommand index {
        synopsis {PATHNAME index INDEX}
        summary {Gives the number of the place that INDEX names.}
        description {
            Changes an index of any form to a number from 0. A number past the end gives the length of the text.
        }
        returns {An integer.}
        see {{spinbox icursor}}
        example {
            spinbox .ix
            .ix insert 0 hello
            .ix index end
        } 5
        example {
            spinbox .ix2
            .ix2 insert 0 hello
            .ix2 index 99
        } 5
        error {spinbox .ix3; .ix3 index foo} {bad spinbox index "foo"} {TK SPINBOX BAD_INDEX}
        error {spinbox .ix4; .ix4 index sel.first} {selection isn't in widget .ix4} {TK SPINBOX NO_SELECTION}
        error {spinbox .ix5; .ix5 index} {wrong # args: should be ".ix5 index string"} {TCL WRONGARGS}
    }

    subcommand insert {
        synopsis {PATHNAME insert INDEX TEXT}
        summary {Inserts TEXT before the character at INDEX.}
        description {
            Puts TEXT into the spinbox before INDEX. With `-validate`, the validation runs first and can reject the change. An spinbox with `-state` `disabled` or `readonly` keeps its text.
        }
        returns {An empty string.}
        see {{spinbox delete} {spinbox get}}
        example {
            spinbox .in
            .in insert 0 world
            .in insert 0 "hello "
            .in get
        } {hello world}
        example {
            spinbox .in2 -state readonly
            .in2 insert 0 abc
            .in2 get
        } {} -note {A readonly spinbox keeps its text.}
        error {spinbox .in3; .in3 insert} {wrong # args: should be ".in3 insert index text"} {TCL WRONGARGS}
        error {spinbox .in4; .in4 insert foo x} {bad spinbox index "foo"} {TK SPINBOX BAD_INDEX}
    }

    subcommand invoke {
        synopsis {PATHNAME invoke ELEMENT}
        summary {Steps the value as a press of an arrow does.}
        description {
            `buttonup` steps the value up and `buttondown` steps it down, by the rules of `-values`, `-increment`, and `-wrap`. The step then runs `-command`. `none` does no step. A spinbox with `-state disabled` keeps its value.
        }
        returns {An empty string.}
        see {{spinbox set} {spinbox configure}}
        example {
            spinbox .iv -from 0 -to 10
            .iv invoke buttonup
            .iv invoke buttonup
            .iv get
        } 2
        example {
            spinbox .iv2 -to 3
            .iv2 set 3
            .iv2 invoke buttonup
            .iv2 get
        } 3 -note {With no `-wrap`, the value stops at `-to`.}
        error {spinbox .iv3; .iv3 invoke bogus} {bad element "bogus": must be none, buttondown, or buttonup} {TCL LOOKUP INDEX element bogus} -tcl 8.6
        error {spinbox .iv3; .iv3 invoke bogus} {bad element "bogus": must be buttondown, buttonup, or none} {TCL LOOKUP INDEX element bogus} -tcl 9.1
        error {spinbox .iv4; .iv4 invoke} {wrong # args: should be ".iv4 invoke elemName"} {TCL WRONGARGS}
    }

    subcommand scan {
        synopsis {PATHNAME scan mark X}
        synopsis {PATHNAME scan dragto X}
        summary {Scrolls the spinbox by a drag of the mouse.}
        description {
            `scan mark` keeps the x coordinate X and the current view. `scan dragto` then scrolls the view by 10 times the distance from that mark to X. The bindings of the middle button use it.
        }
        returns {An empty string.}
        see {{spinbox xview}}
        example {
            spinbox .sc
            .sc scan mark 0
            .sc scan dragto 10
        } {}
        error {spinbox .sc2; .sc2 scan bogus 1} {bad scan option "bogus": must be mark or dragto} {TCL LOOKUP INDEX {scan option} bogus} -tcl 8.6
        error {spinbox .sc2; .sc2 scan bogus 1} {bad scan option "bogus": must be dragto or mark} {TCL LOOKUP INDEX {scan option} bogus} -tcl 9.1
        error {spinbox .sc3; .sc3 scan mark} {wrong # args: should be ".sc3 scan mark|dragto x"} {TCL WRONGARGS}
    }

    subcommand selection {
        synopsis {PATHNAME selection adjust INDEX}
        synopsis {PATHNAME selection clear}
        synopsis {PATHNAME selection element ?ELEMENT?}
        synopsis {PATHNAME selection from INDEX}
        synopsis {PATHNAME selection present}
        synopsis {PATHNAME selection range START END}
        synopsis {PATHNAME selection to INDEX}
        summary {Reads or changes the selected text of the spinbox.}
        description {
            Each form works on the selection of the spinbox:

            - `adjust`: moves the end of the selection that is nearer to INDEX to INDEX, and makes the other end the anchor.
            - `clear`: removes the selection.
            - `element`: with no ELEMENT, gives the selected arrow: `buttonup`, `buttondown`, or `none`. With ELEMENT, selects that arrow.
            - `from`: sets the anchor at INDEX.
            - `present`: gives 1 when the spinbox has a selection, and 0 when it has none.
            - `range`: selects the characters from START up to the character before END.
            - `to`: selects the characters between the anchor and INDEX.
        }
        returns {1 or 0 for `present`, an element for `element` with no ELEMENT, and an empty string for the other forms.}
        see {{spinbox index} {spinbox get}}
        example {
            spinbox .se
            .se insert 0 abcdef
            .se selection range 1 3
            list [.se index sel.first] [.se index sel.last]
        } {1 3}
        example {
            spinbox .se2
            .se2 insert 0 abcdef
            .se2 selection from 2
            .se2 selection to 4
            .se2 selection present
        } 1
        example {
            spinbox .se3
            .se3 insert 0 abcdef
            .se3 selection range 0 2
            .se3 selection clear
            .se3 selection present
        } 0
        example {
            spinbox .se5
            .se5 selection element buttonup
            .se5 selection element
        } buttonup
        error {spinbox .se4; .se4 selection bogus} {bad selection option "bogus": must be adjust, clear, element, from, present, range, or to} {TCL LOOKUP INDEX {selection option} bogus}
        error {spinbox .se6; .se6 selection element bogus} {bad selection element "bogus": must be none, buttondown, or buttonup} {TCL LOOKUP INDEX {selection element} bogus} -tcl 8.6
        error {spinbox .se6; .se6 selection element bogus} {bad selection element "bogus": must be buttondown, buttonup, or none} {TCL LOOKUP INDEX {selection element} bogus} -tcl 9.1
    }

    subcommand set {
        synopsis {PATHNAME set ?TEXT?}
        summary {Gives or sets the text of the spinbox.}
        description {
            With TEXT, replaces the text of the spinbox with TEXT and gives the new text. TEXT need not be in the range or in `-values`. With no TEXT, gives the text, as `get` does. It runs no `-command`. An error of a write trace of `-textvariable` is the error of `set`, and of `invoke`.
        }
        returns {The text of the spinbox.}
        see {{spinbox get} {spinbox invoke}}
        example {
            spinbox .st -to 10
            .st set 5
        } 5
        example {
            spinbox .st2 -values {red green blue}
            .st2 set blue
            .st2 invoke buttondown
            .st2 get
        } green
        error {spinbox .st3; .st3 set a b} {wrong # args: should be ".st3 set ?string?"} {TCL WRONGARGS}
    }

    subcommand validate {
        synopsis {PATHNAME validate}
        summary {Runs the script of `-validatecommand` now.}
        description {
            Runs the validation with the current text, with `%V` set to `forced`, for each mode of `-validate` other than `none`. A false result of the script runs `-invalidcommand`.
        }
        returns {1 when the text is valid or no validation runs, and 0 when the script gives false.}
        see {{spinbox insert}}
        example {
            spinbox .va -validate all -vcmd {string is digit %P}
            .va validate
        } 1
        example {
            spinbox .va2
            .va2 insert 0 abc
            .va2 configure -validate all -vcmd {string is digit %P}
            .va2 validate
        } 0
        error {spinbox .va3; .va3 validate x} {wrong # args: should be ".va3 validate"} {TCL WRONGARGS}
    }

    subcommand xview {
        synopsis {PATHNAME xview}
        synopsis {PATHNAME xview INDEX}
        synopsis {PATHNAME xview moveto FRACTION}
        synopsis {PATHNAME xview scroll N WHAT}
        summary {Reads or changes the horizontal view of a text longer than the spinbox.}
        description {
            With no argument, gives two fractions: the first and the last visible part of the text, from 0 to 1. With INDEX, shows that character at the left side. `moveto` shows the text from FRACTION. `scroll` moves the view by N `units` (characters) or N `pages` (widths of the spinbox). A scrollbar calls these forms with its `-command`.
        }
        returns {Two fractions with no argument, else an empty string.}
        see {scrollbar {spinbox scan}}
        example {
            spinbox .xv
            .xv xview
        } {0.0 1.0} -note {An empty spinbox shows all of its text.}
        example {
            spinbox .xv2
            .xv2 xview moveto 0.5
        } {}
        error {spinbox .xv3; .xv3 xview bogus} {bad spinbox index "bogus"} {TK SPINBOX BAD_INDEX}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the spinbox.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{spinbox configure}}
        example {
            spinbox .cg -width 12
            .cg cget -width
        } 12
        error {spinbox .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {spinbox .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure -all}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the spinbox.}
        description {
            With no argument, gives a list with an entry for each option of Tk, in the order of Tk. `-all` gives the options of ztk too: `-placeholder` and `-placeholderforeground`. With one OPTION, gives its entry, also for an option of ztk: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the spinbox `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An spinbox, a list of entries, or an empty string.}
        see {{spinbox cget}}
        example {
            spinbox .cf -width 12
            .cf configure -width
        } {-width width Width 20 12}
        example {
            spinbox .cf2
            llength [.cf2 configure]
        } 49 -tcl 8.6
        example {
            spinbox .cf9
            llength [.cf9 configure]
        } 52 -tcl 9.1
        example {
            spinbox .cfa
            llength [.cfa configure -all]
        } 51 -tcl 8.6
        example {
            spinbox .cfb
            llength [.cfb configure -all]
        } 52 -tcl 9.1
        error {spinbox .cf3; .cf3 configure -width 5 -font} {value for "-font" missing} {TK VALUE_MISSING}
        error {spinbox .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
