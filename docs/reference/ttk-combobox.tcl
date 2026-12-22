# The widget reference: ttk::combobox. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::combobox {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::combobox PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed combobox: an entry field with a drop-down list of values.}
    description {
        Makes a themed combobox with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The combobox is a `ttk::entry` with an arrow at the right. A click on the arrow, or the Down key, opens a list of the `-values`. A pick from the list sets the text and sends the virtual event `<<ComboboxSelected>>` to the combobox.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the combobox is `TCombobox`, the name of its style. The combobox has each option and each widget command of `ttk::entry`, and adds `-values`, `-height`, `-postcommand`, `current`, and `set`.

        With `-state readonly`, the user can only pick a value from the list. The list closes with the Escape key or a click outside it.

        In the themes of Tk (`default`, `classic`, `alt`, and `clam`), the list is the popdown window of Tk: the toplevel `PATHNAME.popdown` with the listbox `PATHNAME.popdown.f.l`, which `ttk::combobox::Post` and `ttk::combobox::Unpost` show and hide. The other themes draw the list inside the window of the combobox. The style option `-popdown` chooses in any theme: `window` for the popdown of Tk, `drawn` for the drawn list, as in `ttk::style configure TCombobox -popdown drawn`.
    }
    returns {PATHNAME.}
    difference {The drawn list and the style option `-popdown` are additions of ztk. Tk 8.6.16 always uses its popdown window.}
    difference {`-placeholder` and `-placeholderforeground` are additions of ztk. Tk 8.6.16 does not have them.}
    difference {`selection` has `from`, `to`, and `adjust`, as the classic entry has. The `selection` of Tk 8.6.16 has only `clear`, `present`, and `range`.}
    difference {An `insert` scrolls the field to show the insert cursor. Tk 8.6.16 does not scroll the field.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of a read-only option have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL WRONGARGS`.}
    difference {ztk draws the list in the window of the combobox. No toplevel `$cb.popdown` and no listbox exist, and the procedures of Tk such as `ttk::combobox::Post` do not exist. A combobox with no values does not open its list.}
    difference {The requested width differs from Tk 8.6.16 by the width of the arrow and the padding of the theme.}
    see {ttk::entry ttk::label {ttk::combobox current} {ttk::combobox set}}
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
    binding <Control-Key-d> {Does the same as Delete, on Linux.}
    binding <Control-Key-k> {Deletes the text from the insert cursor to the end, on Linux.}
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
    event <<TraverseIn>> {Comes after the Tab key moves the focus to the widget. Selects all of the text and moves the insert cursor to the end, except in a readonly combobox.}
    event <<Clear>> {Deletes the selected text.}
    event <<Undo>> {Undoes the last edit.}
    event <<Redo>> {Makes the last edit that `<<Undo>>` undid again.}
    event <<SelectAll>> {Selects all of the text. `event generate .c <<SelectAll>>` sends it.}
    event <<SelectNone>> {Clears the selection.}
    binding <Button-1> {A press on the arrow, or on a combobox with the state `readonly`, opens the list of `-values`. With the list open, a press on a row selects the row, and a press away from the list closes it.}
    binding <ButtonRelease-1> {After a press that opened the list, a release on a row selects the row.}
    binding <Motion> {With the list open, the row under the pointer is the active row.}
    binding <MouseWheel> {With the list open, scrolls the list.}
    binding <Key-Down> {Opens the list, or with the list open, makes the next row the active row.}
    binding <Key-Up> {With the list open, makes the row before the active row.}
    binding <Key-Return> {With the list open, selects the active row.}
    binding <Key-Escape> {Closes the list with no change of the value.}
    event <<ComboboxSelected>> {The combobox sends it after a row of the list sets the value. The text is then all selected.}
    state focus {The widget has the keyboard focus: the insert cursor shows, and the theme draws the focus ring.}
    state disabled {The widget ignores the keyboard and the pointer, and the theme draws it grayed.}
    state readonly {The text can be selected and copied, and no key changes it.}
    state invalid {A script turns it on with `state invalid`, as the result of a check of the value.}
    state hover {The pointer is over the widget.}
    look {{} focus disabled} -with {-textvariable ::ref::name}
    example {
        ttk::combobox .color -values {red green blue}
        .color current 1
        .color get
    } green
    example {
        ttk::combobox .size -values {S M L} -state readonly
        .size set L
        list [.size get] [.size current]
    } {L 2}
    example {winfo class [ttk::combobox .city]} TCombobox
    error {ttk::combobox .x -foo a} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        ttk::combobox .twice
        ttk::combobox .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::combobox .no.c} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::combobox} {wrong # args: should be "ttk::combobox pathName ?-option value ...?"} {TCL WRONGARGS}
    option -background {
        look {{} #fde68a} -with {-textvariable ::ref::name}
        value COLOR
        type color
        default {}
        dbname windowColor
        dbclass WindowColor
        summary {The color of the field behind the text, in place of the color of the style.}
        description {
            A color is a name such as `white`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. An empty value uses the field color of the style. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            ttk::combobox .tcbbg -background lightyellow
            .tcbbg cget -background
        } lightyellow
        error {ttk::combobox .tcbbg2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TCombobox`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::combobox .tcbcl -class Fancy
            winfo class .tcbcl
        } Fancy
        example {
            ttk::combobox .tcbcl3
            winfo class .tcbcl3
        } TCombobox
        error {
            ttk::combobox .tcbcl2
            .tcbcl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the widget.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. An empty value uses the cursor of the parent.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::combobox .tcbcu -cursor hand2
            .tcbcu cget -cursor
        } hand2
    }
    option -exportselection {
        value BOOLEAN
        type boolean
        default 1
        dbname exportSelection
        dbclass ExportSelection
        summary {Whether the selected text is also the selection of the display for other widgets and programs.}
        description {
            With a true value, a selection in the widget becomes the `PRIMARY` selection, so the `selection get` command gives it. With a false value, the selection stays inside the widget.
        }
        example {
            ttk::combobox .tcbex -exportselection 0
            .tcbex cget -exportselection
        } 0
        error {ttk::combobox .tcbex2 -exportselection x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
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
            A font name, such as `TkTextFont`, or a font description, such as `{Helvetica 12 bold}`. A larger font makes a taller widget, and `-width` counts characters of this font.
        }
        example {
            ttk::combobox .tcbfo
            ttk::combobox .tcbfo2 -font {Helvetica 24}
            expr {[winfo reqheight .tcbfo2] > [winfo reqheight .tcbfo]}
        } 1
        error {ttk::combobox .tcbfo3 -font {Helvetica 12 weird}} {unknown font style "weird"} {TK LOOKUP FONT_STYLE weird}
    }
    option -foreground {
        look {{} #b91c1c #2563eb} -with {-textvariable ::ref::name}
        value COLOR
        type color
        default {}
        dbname textColor
        dbclass TextColor
        summary {The color of the text, in place of the color of the style.}
        description {The color of the text. An empty value uses the color of the style.}
        example {
            ttk::combobox .tcbfg -foreground #123456
            .tcbfg cget -foreground
        } {#123456}
        error {ttk::combobox .tcbfg2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -height {
        value ROWS
        type integer
        default 10
        dbname height
        dbclass Height
        summary {The most rows that the drop-down list shows at a time.}
        description {A list with more values than this count scrolls.}
        noerrors {ztk stores each value at `configure`, as Tk 8.6.16 does.}
        example {
            ttk::combobox .tcbhe -height 5
            .tcbhe cget -height
        } 5
    }
    option -invalidcommand {
        value SCRIPT
        type script
        default {}
        dbname invalidCommand
        dbclass InvalidCommand
        summary {The script that runs when the validation script gives false.}
        description {
            The script runs at the global level after `-validatecommand` gives false. It has the same `%` substitutions as `-validatecommand`. A common use is `bell`.
        }
        noerrors {Each string is a valid script.}
        example {
            ttk::combobox .tcbic -validate key -validatecommand {string is digit %P} -invalidcommand {set ::tcbbad %S}
            .tcbic insert 0 x
            set ::tcbbad
        } x
    }
    option -justify {
        value SIDE
        type justification
        default left
        dbname justify
        dbclass Justify
        summary {The side of the field that the text lines up with, when the text is shorter than the field.}
        description {`left` puts the text at the left edge, `right` at the right edge, and `center` in the middle.}
        values {left center right}
        example {
            ttk::combobox .tcbju -justify right
            .tcbju cget -justify
        } right
        error {ttk::combobox .tcbju2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle} -tcl 8.6
        error {ttk::combobox .tcbju2 -justify middle} {bad justification "middle": must be left, right, center, or ""} {TCL LOOKUP INDEX justification middle} -tcl 9.1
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

    option -placeholder {
        look {{} {Your name}} -with {-textvariable ::ref::empty}
        value TEXT
        type string
        default {}
        dbname placeHolder
        dbclass PlaceHolder
        summary {A hint text that shows while the field is empty.}
        description {
            The field shows the text in the color of `-placeholderforeground` while it has no text. The hint is not part of the value: `get` gives an empty string.
        }
        noerrors {Each string is a valid text.}
        example {
            ttk::combobox .tcbph -placeholder Name
            list [.tcbph get] [.tcbph cget -placeholder]
        } {{} Name}
    }
    option -placeholderforeground {
        look {#b91c1c} -with {-textvariable ::ref::empty -placeholder {Your name}}
        value COLOR
        type color
        default {#b3b3b3}
        dbname placeholderForeground
        dbclass PlaceholderForeground
        summary {The color of the hint text of `-placeholder`.}
        description {The color of the text of `-placeholder` while the field is empty.}
        example {
            ttk::combobox .tcbpf -placeholderforeground gray50
            .tcbpf cget -placeholderforeground
        } gray50
        error {ttk::combobox .tcbpf2 -placeholderforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -postcommand {
        value SCRIPT
        type script
        default {}
        dbname postCommand
        dbclass PostCommand
        summary {A script that runs each time before the list opens.}
        description {
            The script runs at the global level before the list opens, so it can set `-values` to a new list. A combobox with the flag `disabled` does not open its list and runs no script.
        }
        noerrors {Each string is a valid script.}
        example {
            ttk::combobox .tcbpc -postcommand {.tcbpc configure -values [list a b c]}
            pack .tcbpc
            update
            focus -force .tcbpc
            event generate .tcbpc <Down>
            .tcbpc cget -values
        } {a b c}
    }
    option -show {
        look {{} *} -with {-textvariable ::ref::name}
        value CHAR
        type string
        default {}
        dbname show
        dbclass Show
        summary {A character that shows in place of each character of the text, such as for a password.}
        description {
            With a value, the field shows the first character of the value once for each character of the text. `get` gives the real text. An empty value shows the text.
        }
        noerrors {Each string is a valid value.}
        example {
            ttk::combobox .tcbsh -show *
            .tcbsh insert 0 secret
            .tcbsh get
        } secret
    }
    option -state {
        look {normal disabled} -with {-textvariable ::ref::name}
        value STATE
        type string
        default normal
        dbname state
        dbclass State
        summary {Whether the user can change the text: `normal`, `readonly`, or `disabled`.}
        description {
            `readonly` sets the state flag `readonly`: the user can select and copy the text, and `insert` and `delete` make no change. `disabled` sets the flag `disabled`: the widget ignores the keyboard and the pointer and has the disabled look. `normal` clears the two flags. ztk stores each other value with no check.
        }
        choice normal {The text can change.}
        choice readonly {The text is fixed, and the user can select it.}
        choice disabled {The text is fixed, and the widget ignores the keyboard and the pointer.}
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does.}
        example {
            ttk::combobox .tcbst -state readonly
            .tcbst insert 0 abc
            list [.tcbst get] [.tcbst state]
        } {{} readonly}
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TCombobox` or a style of the script such as `Accent.TCombobox`.}
        description {
            An empty value uses the style `TCombobox`. A style name of the script ends with the name of the base style, such as `Accent.TCombobox`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TCombobox -foreground white
            ttk::combobox .tcbsy -style Accent.TCombobox
            .tcbsy cget -style
        } Accent.TCombobox
    }
    option -takefocus {
        value VALUE
        type {boolean, empty, or script}
        default ttk::takefocus
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the widget.}
        description {
            `1` puts the widget in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk. A script, such as the default `ttk::takefocus`, runs with the path of the widget appended, and its result is the answer. `ttk::takefocus` gives 1 when the widget is not disabled and is viewable.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::combobox .tcbtf -takefocus 0
            .tcbtf cget -takefocus
        } 0
    }
    option -textvariable {
        value VAR
        type {variable name}
        default {}
        dbname textVariable
        dbclass Variable
        summary {A global variable that holds the text of the field.}
        description {
            The field shows the value of the global variable VAR. A change of the text sets the variable, and a change of the variable changes the text.
        }
        noerrors {Each name is a valid variable name.}
        example {
            set ::tcbname Ada
            ttk::combobox .tcbtv -textvariable ::tcbname
            .tcbtv insert end " Lovelace"
            set ::tcbname
        } {Ada Lovelace}
    }
    option -validate {
        value MODE
        type mode
        default none
        dbname validate
        dbclass Validate
        summary {The events that run the validation script of `-validatecommand`.}
        description {
            The script of `-validatecommand` runs at each event of the mode. When the script gives false for a change of the text by a key, the change does not happen. An error of the script sets the mode to `none`.
        }
        choice none {No validation.}
        choice key {A change of the text by a key, `insert`, or `delete`.}
        choice focus {The widget gets or loses the focus.}
        choice focusin {The widget gets the focus.}
        choice focusout {The widget loses the focus.}
        choice all {Each of the events above.}
        example {
            ttk::combobox .tcbva -validate key -validatecommand {string is digit %P}
            .tcbva insert 0 12
            .tcbva insert end a
            .tcbva get
        } 12
        error {ttk::combobox .tcbva2 -validate bogus} {bad validate "bogus": must be all, key, focus, focusin, focusout, or none} {TCL LOOKUP INDEX validate bogus}
    }
    option -validatecommand {
        value SCRIPT
        type script
        default {}
        dbname validateCommand
        dbclass ValidateCommand
        summary {The validation script, which gives true for valid text.}
        description {
            Before the script runs, each `%` code in it changes to a value: `%d` is 1 for an insert, 0 for a delete, and -1 for other events. `%i` is the index of the change, `%P` the text after the change, `%s` the text before it, and `%S` the text of the insert or the delete. `%v` is the mode of `-validate`, `%V` the event (`key`, `focusin`, `focusout`, or `forced`), and `%W` the path of the widget.
        }
        noerrors {Each string is a valid script.}
        example {
            ttk::combobox .tcbvc -validate key -validatecommand {set ::tcbargs [list %d %i %P %s %S %V]; expr 1}
            .tcbvc insert 0 ab
            set ::tcbargs
        } {1 0 ab {} ab key}
    }
    option -values {
        value LIST
        type list
        default {}
        dbname values
        dbclass Values
        summary {The list of the values of the drop-down list.}
        description {Each element of the list is one row of the list. `current` gives and sets the text by its index in this list.}
        noerrors {ztk stores each value at `configure`, as Tk 8.6.16 does.}
        example {
            ttk::combobox .tcbvl -values {a {b c}}
            .tcbvl current 1
            .tcbvl get
        } {b c}
    }
    option -width {
        look {8 20 30} -with {-textvariable ::ref::name}
        value CHARS
        type integer
        default 20
        dbname width
        dbclass Width
        summary {The width of the field in average characters of the font.}
        description {The field asks for room for this count of characters. A longer text scrolls inside the field.}
        example {
            ttk::combobox .tcbwi -width 10
            ttk::combobox .tcbwi30 -width 30
            expr {[winfo reqwidth .tcbwi30] > [winfo reqwidth .tcbwi]}
        } 1
        error {ttk::combobox .tcbwi2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::combobox .tcbwi2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -xscrollcommand {
        value PREFIX
        type script
        default {}
        dbname xScrollCommand
        dbclass ScrollCommand
        summary {The command prefix that the field calls when its view changes, for a scrollbar.}
        description {
            When the visible part of the text changes, the field calls the prefix with two fractions appended: the start and the end of the visible part. Give it the `set` command of a horizontal scrollbar. The prefix also runs when the text changes.
        }
        noerrors {Each string is a valid prefix.}
        example {
            ttk::combobox .tcbxs -width 10 -xscrollcommand {lappend ::tcbview}
            pack .tcbxs
            .tcbxs insert 0 [string repeat abc 50]
            update
            lassign [lrange $::tcbview end-1 end] first last
            expr {$last - $first < 1}
        } 1
    }
    subcommand bbox {
        synopsis {PATHNAME bbox INDEX}
        summary {Gives the box of a character of the text.}
        description {
            The box is a list of 4 integers: the x and y of the top left corner in the widget, the width, and the height. The y can be below 0 before the widget is on the screen.
        }
        returns {A list of 4 integers.}
        see {{ttk::combobox index}}
        example {
            ttk::combobox .tcbbb
            .tcbbb insert 0 abc
            llength [.tcbbb bbox 0]
        } 4
        error {ttk::combobox .tcbbb2; .tcbbb2 bbox} {wrong # args: should be ".tcbbb2 bbox index"} {TCL WRONGARGS}
    }
    subcommand current {
        synopsis {PATHNAME current ?INDEX?}
        summary {Gives the index of the text in `-values`, or sets the text to a value of the list.}
        description {
            With no INDEX, gives the index in `-values` of the text of the field, or -1 when the text is not in the list. With INDEX, sets the text to that value of the list. INDEX is a number from 0 or `end`.
        }
        returns {An index, or an empty string.}
        see {{ttk::combobox set}}
        example {
            ttk::combobox .tcbcu -values {red green blue}
            list [.tcbcu current] [.tcbcu current 2] [.tcbcu get] [.tcbcu current]
        } {-1 {} blue 2} -tcl 8.6
        example {
            ttk::combobox .tcbcu -values {red green blue}
            list [.tcbcu current] [.tcbcu current 2] [.tcbcu get] [.tcbcu current]
        } {{} {} blue 2} -tcl 9.1 -note {Tk 9.1 gives the empty string for no current value.}
        example {
            ttk::combobox .tcbcu2 -values {red green}
            .tcbcu2 set purple
            .tcbcu2 current
        } -1 -tcl 8.6
        example {
            ttk::combobox .tcbcu2 -values {red green}
            .tcbcu2 set purple
            .tcbcu2 current
        } {} -tcl 9.1
        error {ttk::combobox .tcbcu3 -values {a b}; .tcbcu3 current 5} {Index 5 out of range} {TTK COMBOBOX IDX_RANGE} -tcl 8.6
        error {ttk::combobox .tcbcu3 -values {a b}; .tcbcu3 current 5} {index "5" out of range} {TTK COMBOBOX IDX_RANGE} -tcl 9.1
        error {ttk::combobox .tcbcu4 -values {a b}; .tcbcu4 current x} {Incorrect index x} {TTK COMBOBOX IDX_VALUE} -tcl 8.6
        error {ttk::combobox .tcbcu4 -values {a b}; .tcbcu4 current x} {bad index "x"} {TTK COMBOBOX IDX_VALUE} -tcl 9.1
        error {ttk::combobox .tcbcu5; .tcbcu5 current 1 2} {wrong # args: should be ".tcbcu5 current ?newIndex?"} {TCL WRONGARGS}
    }
    subcommand delete {
        synopsis {PATHNAME delete FIRST ?LAST?}
        summary {Deletes characters of the text.}
        description {
            Deletes the characters from the index FIRST up to the character before LAST. With no LAST, deletes the one character at FIRST. A LAST before FIRST deletes no character. A field with the flag `readonly` or `disabled` makes no change.
        }
        returns {An empty string.}
        see {{ttk::combobox insert} {ttk::combobox index}}
        example {
            ttk::combobox .tcbde
            .tcbde insert 0 "hello world"
            .tcbde delete 0 6
            .tcbde get
        } world
        example {
            ttk::combobox .tcbde2
            .tcbde2 insert 0 abc
            .tcbde2 delete 0 end
            .tcbde2 get
        } {}
        error {ttk::combobox .tcbde3; .tcbde3 delete} {wrong # args: should be ".tcbde3 delete firstIndex ?lastIndex?"} {TCL WRONGARGS}
    }
    subcommand get {
        synopsis {PATHNAME get}
        summary {Gives the text of the field.}
        description {Gives the whole text, with no change by `-show` and no hint of `-placeholder`.}
        returns {The text.}
        see {{ttk::combobox insert}}
        example {
            ttk::combobox .tcbge
            .tcbge insert 0 hello
            .tcbge get
        } hello
        error {ttk::combobox .tcbge2; .tcbge2 get x} {wrong # args: should be ".tcbge2 get"} {TCL WRONGARGS}
    }
    subcommand icursor {
        synopsis {PATHNAME icursor INDEX}
        summary {Moves the insert cursor before a character.}
        description {Puts the insert cursor before the character at INDEX. The index `insert` then gives that place.}
        returns {An empty string.}
        see {{ttk::combobox index}}
        example {
            ttk::combobox .tcbic2
            .tcbic2 insert 0 hello
            .tcbic2 icursor 2
            .tcbic2 index insert
        } 2
        error {ttk::combobox .tcbic3; .tcbic3 icursor} {wrong # args: should be ".tcbic3 icursor pos"} {TCL WRONGARGS}
    }
    subcommand index {
        synopsis {PATHNAME index INDEX}
        summary {Gives the numeric index of an index of the field.}
        description {
            An index is a number from 0, `end` for the place after the last character, `insert` for the insert cursor, `sel.first` and `sel.last` for the ends of the selection, or `@X` for the character at the x pixel X. A number past the end is the end.
        }
        returns {An integer.}
        see {{ttk::combobox icursor} {ttk::combobox selection}}
        example {
            ttk::combobox .tcbix
            .tcbix insert 0 hello
            list [.tcbix index end] [.tcbix index 2] [.tcbix index 99]
        } {5 2 5}
        error {ttk::combobox .tcbix2; .tcbix2 index bogus} {bad entry index "bogus"} {TTK ENTRY INDEX}
    }
    subcommand insert {
        synopsis {PATHNAME insert INDEX TEXT}
        summary {Inserts a text before a character.}
        description {
            Inserts TEXT before the character at INDEX. An INDEX past the end adds the text at the end. A field with the flag `readonly` or `disabled` makes no change. With `-validate key`, the validation script can stop the insert.
        }
        returns {An empty string.}
        see {{ttk::combobox delete} {ttk::combobox get}}
        example {
            ttk::combobox .tcbin
            .tcbin insert 0 world
            .tcbin insert 0 "hello "
            .tcbin insert end !
            .tcbin get
        } {hello world!}
        error {ttk::combobox .tcbin2; .tcbin2 insert 0} {wrong # args: should be ".tcbin2 insert index text"} {TCL WRONGARGS}
    }
    subcommand selection {
        synopsis {PATHNAME selection clear}
        synopsis {PATHNAME selection present}
        synopsis {PATHNAME selection range START END}
        synopsis {PATHNAME selection from INDEX}
        synopsis {PATHNAME selection to INDEX}
        synopsis {PATHNAME selection adjust INDEX}
        summary {Gives, sets, or clears the selected text of the field.}
        description {
            `clear` clears the selection. `present` gives 1 when the field has selected text, else 0. `range` selects the characters from START up to the character before END.

            `from` sets the anchor of the selection at INDEX. `to` selects from the anchor to INDEX. `adjust` moves the end of the selection that is nearer to INDEX to INDEX.
        }
        returns {An empty string, or 1 or 0 for `present`.}
        see {{ttk::combobox index}}
        example {
            ttk::combobox .tcbse
            .tcbse insert 0 hello
            .tcbse selection range 1 3
            list [.tcbse selection present] [.tcbse index sel.first] [.tcbse index sel.last]
        } {1 1 3}
        example {
            .tcbse selection clear
            .tcbse selection present
        } 0
        error {ttk::combobox .tcbse2; .tcbse2 selection range 0} {wrong # args: should be ".tcbse2 selection range start end"} {TCL WRONGARGS}
        error {ttk::combobox .tcbse3; .tcbse3 selection bogus} {bad command "bogus": must be clear, present, or range} {TCL LOOKUP INDEX command bogus}
    }
    subcommand set {
        synopsis {PATHNAME set VALUE}
        summary {Sets the text of the field.}
        description {
            Replaces the text with VALUE. The value does not need to be in `-values`. `set` works also with `-state readonly`.
        }
        returns {An empty string.}
        see {{ttk::combobox current}}
        example {
            ttk::combobox .tcbse -state readonly -values {a b}
            .tcbse set b
            .tcbse get
        } b
        error {ttk::combobox .tcbse2; .tcbse2 set} {wrong # args: should be ".tcbse2 set value"} {TCL WRONGARGS}
    }
    subcommand validate {
        synopsis {PATHNAME validate}
        summary {Runs the validation script now and gives its result.}
        description {
            Runs `-validatecommand` with the event `forced`, in each mode of `-validate`, also `none`. A false result runs `-invalidcommand`. With no `-validatecommand`, the result is 1.
        }
        returns {1 or 0.}
        see {{ttk::combobox configure}}
        example {
            ttk::combobox .tcbvd -validatecommand {string is digit %P}
            .tcbvd insert 0 abc
            .tcbvd validate
        } 0
        example {
            ttk::combobox .tcbvd2
            .tcbvd2 validate
        } 1
        error {ttk::combobox .tcbvd3; .tcbvd3 validate x} {wrong # args: should be ".tcbvd3 validate"} {TCL WRONGARGS}
    }
    subcommand xview {
        synopsis {PATHNAME xview}
        synopsis {PATHNAME xview INDEX}
        synopsis {PATHNAME xview moveto FRACTION}
        synopsis {PATHNAME xview scroll COUNT units|pages}
        summary {Gives or moves the visible part of a text longer than the field.}
        description {
            With no argument, gives two fractions: the start and the end of the visible part of the text. With INDEX, scrolls so that the character at INDEX is at the left edge. `moveto` puts the fraction FRACTION of the text at the left edge. `scroll` moves by COUNT characters or COUNT widths of the field.
        }
        returns {Two fractions, or an empty string.}
        see {{ttk::combobox configure}}
        example {
            ttk::combobox .tcbxv
            .tcbxv xview
        } {0.0 1.0}
        example {
            ttk::combobox .tcbxv2 -width 5
            pack .tcbxv2
            .tcbxv2 insert 0 [string repeat abc 50]
            .tcbxv2 xview moveto 0
            update
            lindex [.tcbxv2 xview] 0
        } 0.0
        error {ttk::combobox .tcbxv3; .tcbxv3 xview foo} {bad entry index "foo"} {TTK ENTRY INDEX}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::combobox instate}}
        example {
            ttk::combobox .tcbsx
            .tcbsx state {disabled}
        } !disabled
        example {
            ttk::combobox .tcbsx2
            .tcbsx2 state {disabled invalid}
            .tcbsx2 instate {disabled invalid}
        } 1
        example {
            ttk::combobox .tcbsx3
            set undo [.tcbsx3 state readonly]
            .tcbsx3 state $undo
            .tcbsx3 instate readonly
        } 0
        error {ttk::combobox .tcbsx4; .tcbsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::combobox .tcbsx5; .tcbsx5 state a b} {wrong # args: should be ".tcbsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::combobox state}}
        example {
            ttk::combobox .tcbis
            .tcbis state disabled
            list [.tcbis instate disabled] [.tcbis instate !disabled]
        } {1 0}
        example {
            ttk::combobox .tcbis2
            .tcbis2 instate !disabled {list ok}
        } ok
        error {ttk::combobox .tcbis3; .tcbis3 instate} {wrong # args: should be ".tcbis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::combobox .tcbis4; .tcbis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `textarea`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::combobox state}}
        example {
            ttk::combobox .tcbid
            .tcbid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::combobox .tcbid2; .tcbid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::combobox .tcbid3; .tcbid3 identify 1} {wrong # args: should be ".tcbid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::combobox configure}}
        example {
            ttk::combobox .tcbcg -cursor hand2
            .tcbcg cget -cursor
        } hand2
        error {ttk::combobox .tcbcg3; .tcbcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::combobox .tcbcg4; .tcbcg4 cget} {wrong # args: should be ".tcbcg4 cget option"} {TCL WRONGARGS}
    }
    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the widget.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{ttk::combobox cget}}
        example {
            ttk::combobox .tcbcf -cursor hand2
            .tcbcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::combobox .tcbcf3
            llength [.tcbcf3 configure]
        } 20 -tcl 8.6
        example {
            ttk::combobox .tcbcf3
            llength [.tcbcf3 configure]
        } 23 -tcl 9.1
        error {ttk::combobox .tcbcf4; .tcbcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::combobox .tcbcf5; .tcbcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
