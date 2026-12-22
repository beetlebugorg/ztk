# The widget reference: ttk::entry. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::entry {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::entry PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed entry: a field of one line of text that the user can edit.}
    description {
        Makes a themed entry with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The user types into the field, and a script reads the text with `get` or through `-textvariable`.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the entry is `TEntry`, the name of its style. In ztk the entry uses the code and the CSS rules of the classic `entry`, and it has the key bindings of the classic entry.

        An index of the text is a number from 0, `end`, `insert`, `sel.first`, `sel.last`, or `@X` for a pixel. `-validate` and `-validatecommand` check each change of the text.
    }
    returns {PATHNAME.}
    difference {`-placeholder`, `-placeholderforeground`, `-spellcheck`, `-spelllanguage`, and `-autocorrect` are additions of ztk. Tk 8.6.16 does not have them.}
    difference {An `insert` scrolls the field to show the insert cursor. Tk 8.6.16 does not scroll the field.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of a read-only option have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL WRONGARGS`.}
    see {ttk::button ttk::label {ttk::entry insert} {ttk::entry get}}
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
    event <<TraverseIn>> {Comes after the Tab key moves the focus to the widget. Selects all of the text and moves the insert cursor to the end.}
    event <<Clear>> {Deletes the selected text.}
    event <<Undo>> {Undoes the last edit.}
    event <<Redo>> {Makes the last edit that `<<Undo>>` undid again.}
    event <<SelectAll>> {Selects all of the text. `event generate .e <<SelectAll>>` sends it.}
    event <<SelectNone>> {Clears the selection.}
    state focus {The widget has the keyboard focus: the insert cursor shows, and the theme draws the focus ring.}
    state disabled {The widget ignores the keyboard and the pointer, and the theme draws it grayed.}
    state readonly {The text can be selected and copied, and no key changes it.}
    state invalid {A script turns it on with `state invalid`, as the result of a check of the value.}
    state hover {The pointer is over the widget.}
    look {{} focus disabled} -with {-textvariable ::ref::name}
    example {
        ttk::entry .name
        .name insert 0 Ada
        .name get
    } Ada
    example {winfo class [ttk::entry .city]} TEntry
    error {ttk::entry .x -command x} {unknown option "-command"} {TK LOOKUP OPTION -command} -note {An entry has no command.}
    error {
        ttk::entry .twice
        ttk::entry .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::entry .no.e} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::entry} {wrong # args: should be "ttk::entry pathName ?-option value ...?"} {TCL WRONGARGS}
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
            ttk::entry .tebg -background lightyellow
            .tebg cget -background
        } lightyellow
        error {ttk::entry .tebg2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TEntry`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::entry .tecl -class Fancy
            winfo class .tecl
        } Fancy
        example {
            ttk::entry .tecl3
            winfo class .tecl3
        } TEntry
        error {
            ttk::entry .tecl2
            .tecl2 configure -class Other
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
            ttk::entry .tecu -cursor hand2
            .tecu cget -cursor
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
            ttk::entry .teex -exportselection 0
            .teex cget -exportselection
        } 0
        error {ttk::entry .teex2 -exportselection x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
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
            ttk::entry .tefo
            ttk::entry .tefo2 -font {Helvetica 24}
            expr {[winfo reqheight .tefo2] > [winfo reqheight .tefo]}
        } 1
        error {ttk::entry .tefo3 -font {Helvetica 12 weird}} {unknown font style "weird"} {TK LOOKUP FONT_STYLE weird}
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
            ttk::entry .tefg -foreground #123456
            .tefg cget -foreground
        } {#123456}
        error {ttk::entry .tefg2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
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
            ttk::entry .teic -validate key -validatecommand {string is digit %P} -invalidcommand {set ::tebad %S}
            .teic insert 0 x
            set ::tebad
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
            ttk::entry .teju -justify right
            .teju cget -justify
        } right
        error {ttk::entry .teju2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle} -tcl 8.6
        error {ttk::entry .teju2 -justify middle} {bad justification "middle": must be left, right, center, or ""} {TCL LOOKUP INDEX justification middle} -tcl 9.1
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
            ttk::entry .teph -placeholder Name
            list [.teph get] [.teph cget -placeholder]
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
            ttk::entry .tepf -placeholderforeground gray50
            .tepf cget -placeholderforeground
        } gray50
        error {ttk::entry .tepf2 -placeholderforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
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
            ttk::entry .tesh -show *
            .tesh insert 0 secret
            .tesh get
        } secret
    }
    option -autocorrect {
        value BOOLEAN
        type boolean
        default 0
        dbname autoCorrect
        dbclass AutoCorrect
        summary {Replaces a word with the correction of the system when a separator ends it.}
        description {
            With 1, a space or one of `. , ; : ! ?` that the user types right after a word replaces the word with the automatic correction of the spell check of the system, when the system gives one that differs. The replace and the typed character are one undo step. A field with `-show` gets no correction. The default is 0, as the option rewrites what the user types, and the option database can turn it on: `option add *TEntry.autoCorrect 1`. The option acts on macOS, where the system has a correction; on another platform it has no effect yet. This option is an addition of ztk.
        }
        example {
            ttk::entry .autocorrect -autocorrect 1
            .autocorrect cget -autocorrect
        } {1}
        error {ttk::entry .autocorrect2 -autocorrect maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -spellcheck {
        value BOOLEAN
        type boolean
        default 0
        dbname spellCheck
        dbclass SpellCheck
        summary {Underlines the misspelled words with the spell check of the system.}
        description {
            With 1, the field draws a wavy line under each word that the spell check of the system does not know, in the color `spelling-error` of the theme, and the text menu offers the suggestions for the word: with Add to dictionary and Ignore in the Windows look, and with Ignore Spelling and Learn Spelling in the macOS look. A disabled or readonly field, or a field with `-show` gets no check. The check runs on the visible text after a pause of 300 ms in the typing. The default is 0, as a field often holds names or code, and the option database can turn it on: `option add *TEntry.spellCheck 1`. Windows and macOS have the spell check of the system; on another platform the option has no effect yet. This option is an addition of ztk.
        }
        example {
            ttk::entry .spellcheck -spellcheck 1
            .spellcheck cget -spellcheck
        } {1}
        error {ttk::entry .spellcheck2 -spellcheck maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -spelllanguage {
        value LANGUAGE
        type string
        default {}
        dbname spellLanguage
        dbclass SpellLanguage
        summary {The language of the spell check, such as `en-US` or `fr-FR`.}
        description {
            A language tag of BCP 47. Empty: the language of the user. A language with no dictionary on the system gives no underline. A change clears the words that the field checked. This option is an addition of ztk.
        }
        example {
            ttk::entry .spelllanguage -spelllanguage de-DE
            .spelllanguage cget -spelllanguage
        } {de-DE}
        noerrors {Each string is a valid language: a tag with no dictionary gives no check.}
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
            ttk::entry .test -state readonly
            .test insert 0 abc
            list [.test get] [.test state]
        } {{} readonly}
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TEntry` or a style of the script such as `Accent.TEntry`.}
        description {
            An empty value uses the style `TEntry`. A style name of the script ends with the name of the base style, such as `Accent.TEntry`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TEntry -foreground white
            ttk::entry .tesy -style Accent.TEntry
            .tesy cget -style
        } Accent.TEntry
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
            ttk::entry .tetf -takefocus 0
            .tetf cget -takefocus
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
            set ::tename Ada
            ttk::entry .tetv -textvariable ::tename
            .tetv insert end " Lovelace"
            set ::tename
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
            ttk::entry .teva -validate key -validatecommand {string is digit %P}
            .teva insert 0 12
            .teva insert end a
            .teva get
        } 12
        error {ttk::entry .teva2 -validate bogus} {bad validate "bogus": must be all, key, focus, focusin, focusout, or none} {TCL LOOKUP INDEX validate bogus}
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
            ttk::entry .tevc -validate key -validatecommand {set ::teargs [list %d %i %P %s %S %V]; expr 1}
            .tevc insert 0 ab
            set ::teargs
        } {1 0 ab {} ab key}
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
            ttk::entry .tewi -width 10
            ttk::entry .tewi30 -width 30
            expr {[winfo reqwidth .tewi30] > [winfo reqwidth .tewi]}
        } 1
        error {ttk::entry .tewi2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::entry .tewi2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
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
            ttk::entry .texs -width 10 -xscrollcommand {lappend ::teview}
            pack .texs
            .texs insert 0 [string repeat abc 50]
            update
            lassign [lrange $::teview end-1 end] first last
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
        see {{ttk::entry index}}
        example {
            ttk::entry .tebb
            .tebb insert 0 abc
            llength [.tebb bbox 0]
        } 4
        error {ttk::entry .tebb2; .tebb2 bbox} {wrong # args: should be ".tebb2 bbox index"} {TCL WRONGARGS}
    }
    subcommand delete {
        synopsis {PATHNAME delete FIRST ?LAST?}
        summary {Deletes characters of the text.}
        description {
            Deletes the characters from the index FIRST up to the character before LAST. With no LAST, deletes the one character at FIRST. A LAST before FIRST deletes no character. A field with the flag `readonly` or `disabled` makes no change.
        }
        returns {An empty string.}
        see {{ttk::entry insert} {ttk::entry index}}
        example {
            ttk::entry .tede
            .tede insert 0 "hello world"
            .tede delete 0 6
            .tede get
        } world
        example {
            ttk::entry .tede2
            .tede2 insert 0 abc
            .tede2 delete 0 end
            .tede2 get
        } {}
        error {ttk::entry .tede3; .tede3 delete} {wrong # args: should be ".tede3 delete firstIndex ?lastIndex?"} {TCL WRONGARGS}
    }
    subcommand get {
        synopsis {PATHNAME get}
        summary {Gives the text of the field.}
        description {Gives the whole text, with no change by `-show` and no hint of `-placeholder`.}
        returns {The text.}
        see {{ttk::entry insert}}
        example {
            ttk::entry .tege
            .tege insert 0 hello
            .tege get
        } hello
        error {ttk::entry .tege2; .tege2 get x} {wrong # args: should be ".tege2 get"} {TCL WRONGARGS}
    }
    subcommand icursor {
        synopsis {PATHNAME icursor INDEX}
        summary {Moves the insert cursor before a character.}
        description {Puts the insert cursor before the character at INDEX. The index `insert` then gives that place.}
        returns {An empty string.}
        see {{ttk::entry index}}
        example {
            ttk::entry .teic2
            .teic2 insert 0 hello
            .teic2 icursor 2
            .teic2 index insert
        } 2
        error {ttk::entry .teic3; .teic3 icursor} {wrong # args: should be ".teic3 icursor pos"} {TCL WRONGARGS}
    }
    subcommand index {
        synopsis {PATHNAME index INDEX}
        summary {Gives the numeric index of an index of the field.}
        description {
            An index is a number from 0, `end` for the place after the last character, `insert` for the insert cursor, `sel.first` and `sel.last` for the ends of the selection, or `@X` for the character at the x pixel X. A number past the end is the end.
        }
        returns {An integer.}
        see {{ttk::entry icursor} {ttk::entry selection}}
        example {
            ttk::entry .teix
            .teix insert 0 hello
            list [.teix index end] [.teix index 2] [.teix index 99]
        } {5 2 5}
        error {ttk::entry .teix2; .teix2 index bogus} {bad entry index "bogus"} {TTK ENTRY INDEX}
    }
    subcommand insert {
        synopsis {PATHNAME insert INDEX TEXT}
        summary {Inserts a text before a character.}
        description {
            Inserts TEXT before the character at INDEX. An INDEX past the end adds the text at the end. A field with the flag `readonly` or `disabled` makes no change. With `-validate key`, the validation script can stop the insert.
        }
        returns {An empty string.}
        see {{ttk::entry delete} {ttk::entry get}}
        example {
            ttk::entry .tein
            .tein insert 0 world
            .tein insert 0 "hello "
            .tein insert end !
            .tein get
        } {hello world!}
        error {ttk::entry .tein2; .tein2 insert 0} {wrong # args: should be ".tein2 insert index text"} {TCL WRONGARGS}
    }
    subcommand selection {
        synopsis {PATHNAME selection clear}
        synopsis {PATHNAME selection present}
        synopsis {PATHNAME selection range START END}
        summary {Gives, sets, or clears the selected text of the field.}
        description {
            `clear` clears the selection. `present` gives 1 when the field has selected text, else 0. `range` selects the characters from START up to the character before END.
        }
        returns {An empty string, or 1 or 0 for `present`.}
        see {{ttk::entry index}}
        example {
            ttk::entry .tese
            .tese insert 0 hello
            .tese selection range 1 3
            list [.tese selection present] [.tese index sel.first] [.tese index sel.last]
        } {1 1 3}
        example {
            .tese selection clear
            .tese selection present
        } 0
        error {ttk::entry .tese2; .tese2 selection range 0} {wrong # args: should be ".tese2 selection range start end"} {TCL WRONGARGS}
        error {ttk::entry .tese3; .tese3 selection bogus} {bad command "bogus": must be clear, present, or range} {TCL LOOKUP INDEX command bogus}
    }
    subcommand validate {
        synopsis {PATHNAME validate}
        summary {Runs the validation script now and gives its result.}
        description {
            Runs `-validatecommand` with the event `forced`, in each mode of `-validate`, also `none`. A false result runs `-invalidcommand`. With no `-validatecommand`, the result is 1.
        }
        returns {1 or 0.}
        see {{ttk::entry configure}}
        example {
            ttk::entry .tevd -validatecommand {string is digit %P}
            .tevd insert 0 abc
            .tevd validate
        } 0
        example {
            ttk::entry .tevd2
            .tevd2 validate
        } 1
        error {ttk::entry .tevd3; .tevd3 validate x} {wrong # args: should be ".tevd3 validate"} {TCL WRONGARGS}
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
        see {{ttk::entry configure}}
        example {
            ttk::entry .texv
            .texv xview
        } {0.0 1.0}
        example {
            ttk::entry .texv2 -width 5
            pack .texv2
            .texv2 insert 0 [string repeat abc 50]
            .texv2 xview moveto 0
            update
            lindex [.texv2 xview] 0
        } 0.0
        error {ttk::entry .texv3; .texv3 xview foo} {bad entry index "foo"} {TTK ENTRY INDEX}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::entry instate}}
        example {
            ttk::entry .tesx
            .tesx state {disabled}
        } !disabled
        example {
            ttk::entry .tesx2
            .tesx2 state {disabled invalid}
            .tesx2 state
        } {disabled invalid}
        example {
            ttk::entry .tesx3
            set undo [.tesx3 state readonly]
            .tesx3 state $undo
            .tesx3 instate readonly
        } 0
        error {ttk::entry .tesx4; .tesx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::entry .tesx5; .tesx5 state a b} {wrong # args: should be ".tesx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::entry state}}
        example {
            ttk::entry .teis
            .teis state disabled
            list [.teis instate disabled] [.teis instate !disabled]
        } {1 0}
        example {
            ttk::entry .teis2
            .teis2 instate !disabled {list ok}
        } ok
        error {ttk::entry .teis3; .teis3 instate} {wrong # args: should be ".teis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::entry .teis4; .teis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `textarea`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::entry state}}
        example {
            ttk::entry .teid
            .teid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::entry .teid2; .teid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::entry .teid3; .teid3 identify 1} {wrong # args: should be ".teid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::entry configure}}
        example {
            ttk::entry .tecg -cursor hand2
            .tecg cget -cursor
        } hand2
        error {ttk::entry .tecg3; .tecg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::entry .tecg4; .tecg4 cget} {wrong # args: should be ".tecg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::entry cget}}
        example {
            ttk::entry .tecf -cursor hand2
            .tecf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::entry .tecf3
            llength [.tecf3 configure]
        } 17 -tcl 8.6
        example {
            ttk::entry .tecf3
            llength [.tecf3 configure]
        } 20 -tcl 9.1
        error {ttk::entry .tecf4; .tecf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::entry .tecf5; .tecf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
