# The widget reference: menu. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command menu {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {menu PATHNAME ?OPTION VALUE ...?}
    summary {Makes a menu: a list of entries that run commands, set variables, or open other menus.}
    description {
        Makes a menu widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A menu holds entries, which `add` and `insert` make. A menu shows as the menu bar of a toplevel (its `-menu`), as the menu of a `menubutton`, as a cascade of another menu, or as a popup menu of `post` or `tk_popup`.

        Each entry has a type:

        - `command`: runs its `-command` script.
        - `checkbutton`: changes a variable between `-onvalue` and `-offvalue`.
        - `radiobutton`: sets a variable to its `-value`.
        - `cascade`: opens the menu of its `-menu`.
        - `separator`: draws a line between groups of entries.
        - `tearoff`: the entry at index 0 of a menu with `-tearoff 1`.

        Many widget commands take an index of an entry. An index is one of these forms:

        - A number from 0. A number past the end is the last entry.
        - `end` or `last`: the last entry.
        - `active`: the active entry, or `none`.
        - `none`: no entry.
        - `@Y`: the entry at the pixel row Y of the menu.
        - A pattern: the first entry whose label matches the pattern, by the rules of `string match`.

        The parent of PATHNAME must exist, and PATHNAME must not. A menu is a `Menu` in CSS and for the option database. On macOS and Windows, the menu bar and the popup menus are the menus of the system. On Wayland, a posted menu is a popup surface. On X11 and the web, ztk renders the menus inside the window.
    }
    returns {PATHNAME.}
    difference {A tearoff entry shows as a line. A click on it does not tear off the menu, so `-tearoffcommand` has no effect.}
    difference {The entry options `-image`, `-bitmap`, `-compound`, `-hidemargin`, and `-columnbreak` are stored and have no effect on a menu that ztk renders. `-activeborderwidth` is stored with no effect.}
    difference {The errors of a bad index and of a bad entry type have the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TK MENU INDEX`.}
    see {menubutton toplevel {menu add} {menu invoke} {menu entryconfigure}}
    example {
        menu .file -tearoff 0
        .file add command -label Open -command {set ::action open}
        .file add separator
        .file add command -label Quit
        .file invoke Open
        set action
    } open
    example {
        menu .menubar
        menu .menubar.edit -tearoff 0
        .menubar add cascade -label Edit -menu .menubar.edit
        . configure -menu .menubar
        .menubar type end
    } cascade
    example {winfo class [menu .go]} Menu
    error {menu .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        menu .twice
        menu .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {menu .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {menu} {wrong # args: should be "menu pathName ?-option value ...?"} {TCL WRONGARGS}
    option -activebackground {
        value COLOR
        type color
        default {#ececec}
        dbname activeBackground
        dbclass Foreground
        summary {The background color of the active entry.}
        description {
            The entry under the pointer, or the entry of `activate`, has this background. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            menu .activebackground -activebackground {#336699}
            .activebackground cget -activebackground
        } {#336699}
        error {menu .activebackground2 -activebackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -activeborderwidth {
        value DISTANCE
        type {screen distance}
        default 1
        dbname activeBorderWidth
        dbclass BorderWidth
        summary {The width of the border of the active entry.}
        description {
            In Tk, the active entry has a 3-D border of this width. ztk stores the value with no effect.
        }
        example {
            menu .activeborderwidth -activeborderwidth 4
            .activeborderwidth cget -activeborderwidth
        } 4
        error {menu .activeborderwidth2 -activeborderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {menu .activeborderwidth2 -activeborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -activeforeground {
        value COLOR
        type color
        default {#000000}
        dbname activeForeground
        dbclass Background
        summary {The text color of the active entry.}
        description {
            The color of the text while the pointer is over the menu or its state is `active`.
        }
        example {
            menu .activeforeground -activeforeground {#336699}
            .activeforeground cget -activeforeground
        } {#336699}
        error {menu .activeforeground2 -activeforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -activerelief {
        value RELIEF
        type relief
        default raised
        dbname activeRelief
        dbclass Relief
        tcl 9.1
        summary {The relief of the active entry, in Tcl 9.1 mode.}
        description {
            The relief of the border of the entry under the pointer. Tk 9 has this option, so it exists only in Tcl 9.1 mode.
        }
        example {
            menu .activerelief -activerelief sunken
            .activerelief cget -activerelief
        } sunken
        error {menu .activerelief2 -activerelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -background {
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the menu.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            menu .background -background {#336699}
            .background cget -background
        } {#336699}
        error {menu .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        value DISTANCE
        type {screen distance}
        default 1
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the menu.}
        description {
            The width of the border around the menu. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            menu .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {menu .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {menu .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default arrow
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the menu.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            menu .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {menu .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -disabledforeground {
        value COLOR
        type color
        default {#a3a3a3}
        dbname disabledForeground
        dbclass DisabledForeground
        summary {The color of the label of an entry while its state is disabled.}
        description {
            The color of the text of an entry with `-state disabled`.
        }
        example {
            menu .disabledforeground -disabledforeground {#336699}
            .disabledforeground cget -disabledforeground
        } {#336699}
        error {menu .disabledforeground2 -disabledforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -font {
        value FONT
        type font
        default TkMenuFont
        dbname font
        dbclass Font
        summary {The font of the labels and the accelerators of the entries.}
        description {
            A font name, such as `TkDefaultFont`, or a font description, such as `{Helvetica 12 bold}`. A family that does not exist falls back to a font of the system.
        }
        example {
            menu .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {menu .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {menu .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -foreground {
        value COLOR
        type color
        default {#000000}
        dbname foreground
        dbclass Foreground
        summary {The color of the labels of the entries.}
        description {
            The color of the text. `-fg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            menu .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {menu .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -postcommand {
        value SCRIPT
        type script
        default {}
        dbname postCommand
        dbclass Command
        summary {A script that runs before the menu shows.}
        description {
            `post`, a click on a menubutton, and a cascade run the script before the menu shows, so the script can change the entries.
        }
        example {
            menu .postcommand -postcommand {set ::opened 1}
            .postcommand post 0 0
            set opened
        } 1
        noerrors {ztk stores each script with no check.}
    }
    option -relief {
        value RELIEF
        type relief
        default raised
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. The theme draws the border, and the CSS of the theme can give a relief its own look with `border-style`.
        }
        values {flat groove raised ridge solid sunken}
        example {
            menu .relief -relief groove
            .relief cget -relief
        } groove
        error {menu .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -selectcolor {
        value COLOR
        type color
        default {#000000}
        dbname selectColor
        dbclass Background
        summary {The color of the indicator of a selected checkbutton or radiobutton entry.}
        description {
            An entry can replace the color with its own `-selectcolor`.
        }
        example {
            menu .selectcolor -selectcolor {#336699}
            .selectcolor cget -selectcolor
        } {#336699}
        error {menu .selectcolor2 -selectcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -takefocus {
        value TEXT
        type string
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the menu.}
        description {
            `1` puts the menu in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            menu .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -tearoff {
        value BOOLEAN
        type boolean
        default 1
        dbname tearOff
        dbclass TearOff
        summary {Whether the menu has a tearoff entry at index 0.}
        description {
            With a true value, the first entry of the menu is a tearoff entry, and the entries of `add` start at index 1. ztk draws a tearoff entry as a line, and a click on it does not tear off the menu.
        }
        example {
            menu .tearoff -tearoff 0
            .tearoff add command -label Open
            .tearoff index Open
        } 0 -note {With no tearoff entry, the first entry has the index 0.}
        error {menu .tearoff2 -tearoff maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -tearoffcommand {
        value SCRIPT
        type script
        default {}
        dbname tearOffCommand
        dbclass TearOffCommand
        summary {A command prefix that runs when the user tears off the menu.}
        description {
            In Tk, the prefix runs with the names of the menu and of its new toplevel. ztk does not tear off a menu, so it stores the value with no effect.
        }
        example {
            menu .tearoffcommand -tearoffcommand {set ::done 1}
            .tearoffcommand cget -tearoffcommand
        } {set ::done 1}
        noerrors {ztk stores each prefix with no check.}
    }
    option -title {
        value TEXT
        type string
        default {}
        dbname title
        dbclass Title
        summary {The title of the window of a torn-off menu.}
        description {
            In Tk, the toplevel of a torn-off menu has this title. An empty value uses the label of the menubutton or the cascade.
        }
        example {
            menu .title -title Tools
            .title cget -title
        } Tools
        noerrors {Each string is a valid title.}
    }
    option -type {
        value WORD
        type type
        default normal
        dbname type
        dbclass Type
        summary {The kind of the menu: normal, tearoff, or menubar.}
        description {
            `menubar` is the type of a menu of the `-menu` of a toplevel, `tearoff` the type of a torn-off menu, and `normal` the type of the other menus. `clone` sets the type of a copy.
        }
        values {normal tearoff menubar}
        example {
            menu .type -type tearoff
            .type cget -type
        } tearoff
        error {menu .type2 -type bogus} {bad type "bogus": must be normal, tearoff, or menubar} {TCL LOOKUP INDEX type bogus} -tcl 8.6
        error {menu .type2 -type bogus} {bad type "bogus": must be menubar, normal, or tearoff} {TCL LOOKUP INDEX type bogus} -tcl 9.1
    }

    subcommand activate {
        synopsis {PATHNAME activate INDEX}
        summary {Makes the entry at INDEX the active entry.}
        description {
            The active entry shows with `-activebackground` and `-activeforeground`, and the index `active` gives it. The state of the entry becomes `active`. `none`, a separator, and a disabled entry make no entry active.
        }
        returns {An empty string.}
        see {{menu index}}
        example {
            menu .ac -tearoff 0
            .ac add command -label Open
            .ac activate 0
            .ac index active
        } 0
        error {menu .ac2; .ac2 activate} {wrong # args: should be ".ac2 activate index"} {TCL WRONGARGS}
    }

    subcommand add {
        synopsis {PATHNAME add TYPE ?OPTION VALUE ...?}
        summary {Adds an entry of TYPE at the end of the menu.}
        description {
            TYPE is `command`, `checkbutton`, `radiobutton`, `cascade`, or `separator`. The options set the entry:

            - `-label TEXT`: the text of the entry.
            - `-command SCRIPT`: the script that `invoke` and a click run.
            - `-accelerator TEXT`: a key text at the right side, such as `Ctrl+S`. The script binds the key itself.
            - `-underline INDEX`: the character of the label to underline.
            - `-state STATE`: `normal`, `active`, or `disabled`.
            - `-activebackground`, `-activeforeground`, `-background`, `-foreground`, and `-font`: the colors and the font of the entry. An empty value uses the option of the menu.
            - `-image`, `-bitmap`, `-compound`, `-hidemargin`, and `-columnbreak`: stored for `entrycget`.
            - `-variable`, `-onvalue`, `-offvalue`, `-indicatoron`, `-selectcolor`, and `-selectimage`: the options of a `checkbutton` entry. A `radiobutton` entry has `-value` in place of `-onvalue` and `-offvalue`.
            - `-menu PATHNAME`: the menu that a `cascade` entry opens.

            A separator has the one option `-background`.
        }
        returns {An empty string.}
        see {{menu insert} {menu entryconfigure}}
        example {
            menu .ad -tearoff 0
            .ad add command -label Save -accelerator Ctrl+S
            .ad add checkbutton -label Wrap -variable wrap
            .ad add separator
            list [.ad index end] [.ad type 1]
        } {2 checkbutton}
        error {menu .ad2; .ad2 add bogus} {bad menu entry type "bogus": must be cascade, checkbutton, command, radiobutton, or separator} {TCL LOOKUP INDEX {menu entry type} bogus}
        error {menu .ad3; .ad3 add command -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {menu .ad4; .ad4 add} {wrong # args: should be ".ad4 add type ?-option value ...?"} {TCL WRONGARGS}
    }

    subcommand clone {
        synopsis {PATHNAME clone NEWPATHNAME ?TYPE?}
        summary {Makes a copy of the menu with its entries.}
        description {
            Makes the menu NEWPATHNAME with the options and the entries of the menu. TYPE is the `-type` of the copy: `normal`, `tearoff`, or `menubar`. Tk uses copies for the menu bars and the torn-off menus.
        }
        returns {An empty string.}
        see {{menu configure}}
        example {
            menu .cl -tearoff 0
            .cl add command -label A
            .cl clone .cl.copy tearoff
            list [.cl.copy index end] [.cl.copy cget -type]
        } {0 tearoff}
        error {menu .cl2; .cl2 clone} {wrong # args: should be ".cl2 clone newMenuName ?menuType?"} {TCL WRONGARGS}
        error {menu .cl3; .cl3 clone .cl3.x bogus} {bad menu type "bogus": must be normal, tearoff, or menubar} {TCL LOOKUP INDEX {menu type} bogus} -tcl 8.6
        error {menu .cl3; .cl3 clone .cl3.x bogus} {bad menu type "bogus": must be menubar, normal, or tearoff} {TCL LOOKUP INDEX {menu type} bogus} -tcl 9.1
    }

    subcommand delete {
        synopsis {PATHNAME delete FIRST ?LAST?}
        summary {Deletes the entries from FIRST to LAST.}
        description {
            Deletes the entries from the index FIRST to the index LAST, both included. With no LAST, deletes the one entry at FIRST.
        }
        returns {An empty string.}
        see {{menu add}}
        example {
            menu .de -tearoff 0
            .de add command -label A
            .de add command -label B
            .de add command -label C
            .de delete 0 1
            .de entrycget 0 -label
        } C
        error {menu .de2; .de2 delete} {wrong # args: should be ".de2 delete first ?last?"} {TCL WRONGARGS}
    }

    subcommand entrycget {
        synopsis {PATHNAME entrycget INDEX OPTION}
        summary {Gives the value of an option of the entry at INDEX.}
        description {
            The options of an entry are the options of `add` for its type.
        }
        returns {The value of the option.}
        see {{menu entryconfigure}}
        example {
            menu .ec -tearoff 0
            .ec add command -label Print -accelerator Ctrl+P
            .ec entrycget 0 -accelerator
        } Ctrl+P
        error {menu .ec2 -tearoff 0; .ec2 add command; .ec2 entrycget 0 -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {menu .ec3; .ec3 entrycget 1} {wrong # args: should be ".ec3 entrycget index option"} {TCL WRONGARGS}
    }

    subcommand entryconfigure {
        synopsis {PATHNAME entryconfigure INDEX ?OPTION? ?VALUE? ?OPTION VALUE ...?}
        summary {Gives or sets the options of the entry at INDEX.}
        description {
            With no OPTION, gives a list with an entry for each option of the menu entry. With one OPTION, gives its entry: the option, two empty strings, the default, and the value. With pairs of options and values, sets each option of the menu entry.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{menu entrycget} {menu add}}
        example {
            menu .ef -tearoff 0
            .ef add command -label Open
            .ef entryconfigure 0 -label Close
            .ef entrycget 0 -label
        } Close
        example {
            menu .ef2 -tearoff 0
            .ef2 add command -label Open
            .ef2 entryconfigure 0 -label
        } {-label {} {} {} Open}
        error {menu .ef3 -tearoff 0; .ef3 add command; .ef3 entryconfigure 0 -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }

    subcommand index {
        synopsis {PATHNAME index INDEX}
        summary {Gives the number of the entry that INDEX names.}
        description {
            Changes an index of any form to a number from 0. An index with no entry, such as `end` of an empty menu, gives `none`.
        }
        returns {An integer, or `none`.}
        see {{menu type}}
        example {
            menu .ix -tearoff 0
            .ix add command -label Open
            .ix add command -label Save
            .ix index Sa*
        } 1
        example {
            menu .ix2 -tearoff 0
            .ix2 index end
        } none -tcl 8.6
        example {
            menu .ix2 -tearoff 0
            .ix2 index end
        } {} -tcl 9.1 -note {Tk 9 gives the empty string for no entry.}
        error {menu .ix3; .ix3 index bogus} {bad menu entry index "bogus"} {TK MENU INDEX}
        error {menu .ix4; .ix4 index} {wrong # args: should be ".ix4 index string"} {TCL WRONGARGS}
    }

    subcommand insert {
        synopsis {PATHNAME insert INDEX TYPE ?OPTION VALUE ...?}
        summary {Inserts an entry of TYPE before the entry at INDEX.}
        description {
            The same as `add`, with the new entry before INDEX in place of at the end. An index past the end adds the entry at the end.
        }
        returns {An empty string.}
        see {{menu add}}
        example {
            menu .in -tearoff 0
            .in add command -label Second
            .in insert 0 command -label First
            .in entrycget 0 -label
        } First
        error {menu .in2; .in2 insert} {wrong # args: should be ".in2 insert index type ?-option value ...?"} {TCL WRONGARGS}
    }

    subcommand invoke {
        synopsis {PATHNAME invoke INDEX}
        summary {Runs the entry at INDEX, as a click does.}
        description {
            A `checkbutton` entry changes its variable, a `radiobutton` entry sets its variable, and then the `-command` script of the entry runs at the global level. A disabled entry, a separator, and `none` run no script and give an empty string.
        }
        returns {The result of the `-command` script, or an empty string.}
        see {{menu add}}
        example {
            menu .iv -tearoff 0
            .iv add command -label Hello -command {string toupper hello}
            .iv invoke 0
        } HELLO
        example {
            menu .iv2 -tearoff 0
            .iv2 add checkbutton -label Grid -variable grid -onvalue on -offvalue off
            .iv2 invoke Grid
            set grid
        } on
        error {menu .iv3; .iv3 invoke} {wrong # args: should be ".iv3 invoke index"} {TCL WRONGARGS}
    }

    subcommand post {
        synopsis {PATHNAME post X Y ?INDEX?}
        summary {Shows the menu at a point of the screen.}
        description {
            Runs `-postcommand`, and then shows the menu with its top left corner at X,Y in pixels of the screen. In Tk, INDEX names the entry to put at X,Y. `tk_popup` uses `post` for a popup menu.
        }
        returns {An empty string.}
        see {{menu unpost}}
        example {
            menu .po -tearoff 0
            .po add command -label Copy
            .po post 100 100
        } {}
        error {menu .po2; .po2 post} {wrong # args: should be ".po2 post x y ?index?"} {TCL WRONGARGS}
    }

    subcommand postcascade {
        synopsis {PATHNAME postcascade INDEX}
        summary {Shows the menu of the cascade entry at INDEX.}
        description {
            Shows the submenu of the cascade entry next to it, and hides the submenu of another cascade of the menu.
        }
        returns {An empty string.}
        see {{menu post}}
        example {
            menu .pc -tearoff 0
            menu .pc.sub -tearoff 0
            .pc add cascade -label More -menu .pc.sub
            .pc postcascade 0
        } {}
        error {menu .pc2; .pc2 postcascade} {wrong # args: should be ".pc2 postcascade index"} {TCL WRONGARGS}
    }

    subcommand type {
        synopsis {PATHNAME type INDEX}
        summary {Gives the type of the entry at INDEX.}
        description {
            Gives `command`, `checkbutton`, `radiobutton`, `cascade`, `separator`, or `tearoff`.
        }
        returns {The type of the entry.}
        see {{menu add}}
        example {
            menu .ty
            .ty type 0
        } tearoff -tcl 8.6 -note {Tk 8.6 gives a menu a tearoff entry by default.}
        example {
            menu .ty -tearoff 1
            .ty type 0
        } tearoff -tcl 9.1
        error {menu .ty2; .ty2 type} {wrong # args: should be ".ty2 type index"} {TCL WRONGARGS}
    }

    subcommand unpost {
        synopsis {PATHNAME unpost}
        summary {Hides the menu that `post` showed.}
        description {
            Hides the menu. A menu that is not posted stays hidden.
        }
        returns {An empty string.}
        see {{menu post}}
        example {
            menu .up
            .up post 0 0
            .up unpost
        } {}
        error {menu .up2; .up2 unpost x} {wrong # args: should be ".up2 unpost"} {TCL WRONGARGS}
    }

    subcommand xposition {
        synopsis {PATHNAME xposition INDEX}
        summary {Gives the x coordinate of the entry at INDEX.}
        description {
            Gives the x in pixels of the left side of the entry, from the left side of the menu.
        }
        returns {An integer.}
        see {{menu yposition}}
        example {
            menu .xp -tearoff 0
            .xp add command -label A
            string is integer [.xp xposition 0]
        } 1
        error {menu .xp2; .xp2 xposition} {wrong # args: should be ".xp2 xposition index"} {TCL WRONGARGS}
    }

    subcommand yposition {
        synopsis {PATHNAME yposition INDEX}
        summary {Gives the y coordinate of the entry at INDEX.}
        description {
            Gives the y in pixels of the top of the entry, from the top of the menu.
        }
        returns {An integer.}
        see {{menu xposition}}
        example {
            menu .yp -tearoff 0
            .yp add command -label A
            .yp add command -label B
            expr {[.yp yposition 1] > [.yp yposition 0]}
        } 1
        error {menu .yp2; .yp2 yposition} {wrong # args: should be ".yp2 yposition index"} {TCL WRONGARGS}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the menu.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{menu configure}}
        example {
            menu .cg -tearoff 0
            .cg cget -tearoff
        } 0
        error {menu .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {menu .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the menu.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{menu cget}}
        example {
            menu .cf -tearoff 0
            .cf configure -tearoff
        } {-tearoff tearOff TearOff 1 0} -tcl 8.6
        example {
            menu .cf -tearoff 0
            .cf configure -tearoff
        } {-tearoff tearOff TearOff 0 0} -tcl 9.1 -note {The default of -tearoff is 0 in Tk 9.}
        example {
            menu .cf2
            llength [.cf2 configure]
        } 20 -tcl 8.6
        example {
            menu .cf2
            llength [.cf2 configure]
        } 21 -tcl 9.1 -note {Tk 9 adds -activerelief.}
        error {menu .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {menu .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
