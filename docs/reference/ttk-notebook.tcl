# The widget reference: ttk::notebook. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::notebook {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::notebook PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed notebook: a row of tabs over an area that shows one page at a time.}
    description {
        Makes a themed notebook with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. Each page is a widget, often a `ttk::frame`, that `add` or `insert` puts in the notebook with a tab. The notebook is the geometry manager of its pages, and it shows only the page of the selected tab.

        A click on a tab selects it. Each change of the selected tab sends the virtual event `<<NotebookTabChanged>>` to the notebook as an idle callback, after the script that made the change. The first `add` also selects a tab and sends the event. `ttk::notebook::enableTraversal` adds the keys Control-Tab and Control-Shift-Tab to move between the tabs.

        A tab is named by an index from 0, by `end`, by `current` for the selected tab, by the path of its page, or by `@X,Y` for the tab at a point. The parent of PATHNAME must exist, and PATHNAME must not. The class of the notebook is `TNotebook`, the name of its style.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    difference {The errors of the widget commands, such as a bad tab or a wrong count of arguments, have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK SLAVE SPEC` or `TCL WRONGARGS`.}
    difference {The row of tabs has the height of the theme, so the requested height and the place of a page differ from Tk 8.6.16. `identify element` gives `tab` on a tab, where Tk 8.6.16 can give an inner element such as `focus`.}
    see {ttk::frame ttk::label {ttk::notebook add} {ttk::notebook select} {ttk::notebook tab}}
    example {
        ttk::notebook .tabs
        ttk::frame .tabs.general
        ttk::frame .tabs.network
        .tabs add .tabs.general -text General
        .tabs add .tabs.network -text Network
        .tabs select .tabs.network
        list [.tabs tabs] [.tabs index current]
    } {{.tabs.general .tabs.network} 1}
    example {winfo class [ttk::notebook .book]} TNotebook
    error {ttk::notebook .x -text a} {unknown option "-text"} {TK LOOKUP OPTION -text} -note {The text of a tab is an option of the tab: see `tab`.}
    error {
        ttk::notebook .twice
        ttk::notebook .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::notebook .no.n} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::notebook} {wrong # args: should be "ttk::notebook pathName ?-option value ...?"} {TCL WRONGARGS}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TNotebook`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::notebook .tnbcl -class Fancy
            winfo class .tnbcl
        } Fancy
        example {
            ttk::notebook .tnbcl3
            winfo class .tnbcl3
        } TNotebook
        error {
            ttk::notebook .tnbcl2
            .tnbcl2 configure -class Other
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
            ttk::notebook .tnbcu -cursor hand2
            .tnbcu cget -cursor
        } hand2
    }
    option -height {
        look {30 60} -with {-width 160}
        value DISTANCE
        type {screen distance}
        default 0
        dbname height
        dbclass Height
        summary {The height of the area of the pages, in place of the height of the largest page.}
        description {A value above 0 sets the height of the page area. 0 makes the area as tall as the tallest page. The row of tabs and the padding add to the requested height.}
        example {
            ttk::notebook .tnbhe -height 100
            ttk::notebook .tnbhe2 -height 200
            expr {[winfo reqheight .tnbhe2] - [winfo reqheight .tnbhe]}
        } 100
        error {ttk::notebook .tnbhe3 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::notebook .tnbhe3 -height x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -padding {
        look {{} 4 16} -with {-width 160 -height 40}
        value PADDING
        type {list of distances}
        default {}
        dbname padding
        dbclass Padding
        summary {The space around the page area, inside the border of the notebook.}
        description {
            A list of 1 to 4 distances: left, top, right, and bottom. A missing third value is the first, and a missing fourth value is the second. The padding adds to the requested size.
        }
        noerrors {ztk stores each value at `configure`, as Tk 8.6.16 does.}
        example {
            ttk::notebook .tnbpa -width 200
            ttk::notebook .tnbpa2 -width 200 -padding 5
            expr {[winfo reqwidth .tnbpa2] - [winfo reqwidth .tnbpa]}
        } 10
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TNotebook` or a style of the script such as `Accent.TNotebook`.}
        description {
            An empty value uses the style `TNotebook`. A style name of the script ends with the name of the base style, such as `Accent.TNotebook`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TNotebook -foreground white
            ttk::notebook .tnbsy -style Accent.TNotebook
            .tnbsy cget -style
        } Accent.TNotebook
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
            ttk::notebook .tnbtf -takefocus 0
            .tnbtf cget -takefocus
        } 0
    }
    option -width {
        look {120 200} -with {-height 40}
        value DISTANCE
        type {screen distance}
        default 0
        dbname width
        dbclass Width
        summary {The width of the area of the pages, in place of the width of the widest page.}
        description {A value above 0 sets the width of the page area. 0 makes the area as wide as the widest page. The padding adds to the requested width.}
        example {
            ttk::notebook .tnbwi -width 200
            ttk::notebook .tnbwi3 -width 300
            expr {[winfo reqwidth .tnbwi3] - [winfo reqwidth .tnbwi]}
        } 100
        error {ttk::notebook .tnbwi2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::notebook .tnbwi2 -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand add {
        synopsis {PATHNAME add PAGE ?OPTION VALUE ...?}
        summary {Adds a page with a tab at the end, or shows a hidden tab again.}
        description {
            PAGE is a widget, a child of the notebook or of its parent. The notebook adds a tab for it at the end of the row, with the tab options of the call. The first tab that is added is selected. For a page that is already in the notebook, `add` sets its options and turns a hidden tab back to `normal`.
        }
        returns {An empty string.}
        see {{ttk::notebook insert} {ttk::notebook tab} {ttk::notebook forget}}
        example {
            ttk::notebook .tnbad
            ttk::frame .tnbad.a
            .tnbad add .tnbad.a -text First
            list [.tnbad tabs] [.tnbad select]
        } {.tnbad.a .tnbad.a}
        error {ttk::notebook .tnbad2; .tnbad2 add .nosuch} {bad window path name ".nosuch"} {TK LOOKUP WINDOW .nosuch}
        error {ttk::notebook .tnbad3; .tnbad3 add} {wrong # args: should be ".tnbad3 add window ?-option value ...?"} {TCL WRONGARGS}
    }
    subcommand insert {
        synopsis {PATHNAME insert POSITION PAGE ?OPTION VALUE ...?}
        summary {Puts a page at a place in the row of tabs.}
        description {
            Puts the tab of PAGE before the tab at POSITION, an index or `end`. A new page gets a new tab. A page that is already in the notebook moves to that place.
        }
        returns {An empty string.}
        see {{ttk::notebook add}}
        example {
            ttk::notebook .tnbin
            foreach p {a b c} {ttk::frame .tnbin.$p}
            .tnbin add .tnbin.a
            .tnbin add .tnbin.b
            .tnbin insert 0 .tnbin.c
            .tnbin tabs
        } {.tnbin.c .tnbin.a .tnbin.b}
        error {ttk::notebook .tnbin2; ttk::frame .tnbin2.a; .tnbin2 insert 9 .tnbin2.a} {Slave index 9 out of bounds} {TTK SLAVE INDEX} -tcl 8.6
        error {ttk::notebook .tnbin2; ttk::frame .tnbin2.a; .tnbin2 insert 9 .tnbin2.a} {Managed window index "9" out of bounds} {TTK MANAGED INDEX} -tcl 9.1
    }
    subcommand forget {
        synopsis {PATHNAME forget TAB}
        summary {Removes a page and its tab from the notebook.}
        description {
            Removes the tab and unmaps its page. The page widget stays. When the selected tab goes, the next tab that is not hidden is selected, else the one before it.
        }
        returns {An empty string.}
        see {{ttk::notebook hide}}
        example {
            ttk::notebook .tnbfo
            foreach p {a b} {ttk::frame .tnbfo.$p; .tnbfo add .tnbfo.$p}
            .tnbfo forget .tnbfo.a
            list [.tnbfo tabs] [winfo exists .tnbfo.a]
        } {.tnbfo.b 1}
        error {ttk::notebook .tnbfo2; .tnbfo2 forget 5} {Slave index 5 out of bounds} {TTK SLAVE INDEX} -tcl 8.6
        error {ttk::notebook .tnbfo2; .tnbfo2 forget 5} {Managed window index "5" out of bounds} {TTK MANAGED INDEX} -tcl 9.1
    }
    subcommand hide {
        synopsis {PATHNAME hide TAB}
        summary {Hides a tab and keeps its page in the notebook.}
        description {
            Sets the state of the tab to `hidden`. The tab has no place in the row, and `tabs` still lists its page. `add` with the page shows the tab again.
        }
        returns {An empty string.}
        see {{ttk::notebook add} {ttk::notebook forget}}
        example {
            ttk::notebook .tnbhi
            foreach p {a b} {ttk::frame .tnbhi.$p; .tnbhi add .tnbhi.$p}
            .tnbhi hide 0
            list [.tnbhi tab 0 -state] [.tnbhi select]
        } {hidden .tnbhi.b}
        error {ttk::notebook .tnbhi2; .tnbhi2 hide bogus} {Invalid slave specification bogus} {TTK SLAVE SPEC} -tcl 8.6
        error {ttk::notebook .tnbhi2; .tnbhi2 hide bogus} {Invalid managed window specification bogus} {TTK MANAGED SPEC} -tcl 9.1
    }
    subcommand index {
        synopsis {PATHNAME index TAB}
        summary {Gives the numeric index of a tab.}
        description {
            Gives the index from 0 of TAB. `end` gives the count of tabs. `current` gives the index of the selected tab, or an empty string with no tab.
        }
        returns {An integer, or an empty string.}
        see {{ttk::notebook tabs}}
        example {
            ttk::notebook .tnbix
            foreach p {a b} {ttk::frame .tnbix.$p; .tnbix add .tnbix.$p}
            list [.tnbix index .tnbix.b] [.tnbix index end] [.tnbix index current]
        } {1 2 0}
        error {ttk::notebook .tnbix2; .tnbix2 index bogus} {Invalid slave specification bogus} {TTK SLAVE SPEC} -tcl 8.6
        error {ttk::notebook .tnbix2; .tnbix2 index bogus} {Invalid managed window specification bogus} {TTK MANAGED SPEC} -tcl 9.1
    }
    subcommand select {
        synopsis {PATHNAME select ?TAB?}
        summary {Gives the page of the selected tab, or selects a tab.}
        description {
            With no TAB, gives the path of the page of the selected tab, or an empty string. With TAB, selects it: the notebook shows its page, unmaps the page of the old tab, and sends `<<NotebookTabChanged>>`.
        }
        returns {The path of a page, or an empty string.}
        see {{ttk::notebook index}}
        example {
            ttk::notebook .tnbse
            foreach p {a b} {ttk::frame .tnbse.$p; .tnbse add .tnbse.$p}
            .tnbse select 1
            .tnbse select
        } .tnbse.b
        example {
            ttk::notebook .tnbse3
            foreach p {a b} {ttk::frame .tnbse3.$p; .tnbse3 add .tnbse3.$p}
            update
            bind .tnbse3 <<NotebookTabChanged>> {lappend ::tnbchanged [%W select]}
            .tnbse3 select 1
            update
            set ::tnbchanged
        } .tnbse3.b
        error {ttk::notebook .tnbse2; ttk::frame .tnbse2.a; .tnbse2 select .tnbse2.a} {.tnbse2.a is not managed by .tnbse2} {TTK SLAVE MANAGER} -tcl 8.6
        error {ttk::notebook .tnbse2; ttk::frame .tnbse2.a; .tnbse2 select .tnbse2.a} {.tnbse2.a is not managed by .tnbse2} {TTK MANAGED MANAGER} -tcl 9.1
    }
    subcommand tab {
        synopsis {PATHNAME tab TAB}
        synopsis {PATHNAME tab TAB OPTION}
        synopsis {PATHNAME tab TAB OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of a tab.}
        description {
            With no OPTION, gives a list of each tab option and its value. With one OPTION, gives its value. With pairs, sets the options. The tab options are these.

            - `-text`: the text of the tab.
            - `-underline`: the index of a character of the text to underline. For no underline it is -1 in Tk 8.6 and empty in Tk 9.1.
            - `-state`: `normal`, `disabled` for a tab that the user cannot select, or `hidden`.
            - `-sticky`: the sides of the page area that a smaller page sticks to, from `n`, `s`, `e`, and `w`. The default `nsew` stretches the page.
            - `-padding`: the space around the page in the page area.
            - `-image` and `-compound`: an image of the tab and its place.
        }
        returns {A list of options and values, a value, or an empty string.}
        see {{ttk::notebook add}}
        example {
            ttk::notebook .tnbta
            ttk::frame .tnbta.a
            .tnbta add .tnbta.a -text First
            .tnbta tab 0
        } {-padding 0 -sticky nsew -state normal -text First -image {} -compound {} -underline -1} -tcl 8.6
        example {
            ttk::notebook .tnbta
            ttk::frame .tnbta.a
            .tnbta add .tnbta.a -text First
            .tnbta tab 0
        } {-padding 0 -sticky nsew -state normal -text First -image {} -compound {} -underline {}} -tcl 9.1
        example {
            ttk::notebook .tnbta2
            ttk::frame .tnbta2.a
            .tnbta2 add .tnbta2.a
            .tnbta2 tab 0 -text Renamed
            .tnbta2 tab 0 -text
        } Renamed
        error {ttk::notebook .tnbta3; ttk::frame .tnbta3.a; .tnbta3 add .tnbta3.a; .tnbta3 tab 0 -state bogus} {bad state "bogus": must be normal, disabled, or hidden} {TCL LOOKUP INDEX state bogus} -tcl 8.6
        error {ttk::notebook .tnbta3; ttk::frame .tnbta3.a; .tnbta3 add .tnbta3.a; .tnbta3 tab 0 -state bogus} {bad state "bogus": must be disabled, hidden, or normal} {TCL LOOKUP INDEX state bogus} -tcl 9.1
        error {ttk::notebook .tnbta4; ttk::frame .tnbta4.a; .tnbta4 add .tnbta4.a; .tnbta4 tab 0 -sticky bogus} {Bad -sticky specification bogus} NONE
        error {ttk::notebook .tnbta5; .tnbta5 tab} {wrong # args: should be ".tnbta5 tab tab ?-option ?value??..."} {TCL WRONGARGS}
    }
    subcommand tabs {
        synopsis {PATHNAME tabs}
        summary {Gives the pages of the notebook in the order of the tabs.}
        description {Gives the path of the page of each tab, with the hidden tabs.}
        returns {A list of paths.}
        see {{ttk::notebook index}}
        example {
            ttk::notebook .tnbtb
            foreach p {a b} {ttk::frame .tnbtb.$p; .tnbtb add .tnbtb.$p}
            .tnbtb tabs
        } {.tnbtb.a .tnbtb.b}
        error {ttk::notebook .tnbtb2; .tnbtb2 tabs x} {wrong # args: should be ".tnbtb2 tabs "} {TCL WRONGARGS}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element|tab? X Y}
        summary {Gives the element or the tab at a point.}
        description {
            With `tab`, gives the index of the tab at the pixel X and Y, or an empty string. With `element` or no word, gives the name of the element at the point, such as `tab`, or an empty string.
        }
        returns {An element name, a tab index, or an empty string.}
        see {{ttk::notebook index}}
        example {
            ttk::notebook .tnbid
            ttk::frame .tnbid.a
            .tnbid add .tnbid.a -text First
            pack .tnbid
            update
            list [.tnbid identify tab 20 12] [.tnbid index @20,12]
        } {0 0}
        error {ttk::notebook .tnbid2; .tnbid2 identify foo 1 1} {bad option "foo": must be element or tab} {TCL LOOKUP INDEX option foo}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::notebook instate}}
        example {
            ttk::notebook .tnbsx
            .tnbsx state {disabled}
        } !disabled
        example {
            ttk::notebook .tnbsx2
            .tnbsx2 state {disabled invalid}
            .tnbsx2 instate {disabled invalid}
        } 1
        example {
            ttk::notebook .tnbsx3
            set undo [.tnbsx3 state readonly]
            .tnbsx3 state $undo
            .tnbsx3 instate readonly
        } 0
        error {ttk::notebook .tnbsx4; .tnbsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::notebook .tnbsx5; .tnbsx5 state a b} {wrong # args: should be ".tnbsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::notebook state}}
        example {
            ttk::notebook .tnbis
            .tnbis state disabled
            list [.tnbis instate disabled] [.tnbis instate !disabled]
        } {1 0}
        example {
            ttk::notebook .tnbis2
            .tnbis2 instate !disabled {list ok}
        } ok
        error {ttk::notebook .tnbis3; .tnbis3 instate} {wrong # args: should be ".tnbis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::notebook .tnbis4; .tnbis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::notebook configure}}
        example {
            ttk::notebook .tnbcg -cursor hand2
            .tnbcg cget -cursor
        } hand2
        error {ttk::notebook .tnbcg3; .tnbcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::notebook .tnbcg4; .tnbcg4 cget} {wrong # args: should be ".tnbcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::notebook cget}}
        example {
            ttk::notebook .tnbcf -cursor hand2
            .tnbcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::notebook .tnbcf3
            llength [.tnbcf3 configure]
        } 7
        error {ttk::notebook .tnbcf4; .tnbcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::notebook .tnbcf5; .tnbcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
