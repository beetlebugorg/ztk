# The reference of the command ttk::style. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ttk::style {
    area styles
    kind command
    since 1.0.0-beta.1
    synopsis {ttk::style SUBCOMMAND ?ARG ...?}
    summary {Gives and sets the options of the styles and the themes of the themed widgets.}
    description {
        A style is a named set of options for the look of a themed widget, such as `TButton`. A style name of the script adds a prefix and a dot to a base style, such as `Accent.TButton`, and a widget uses it with `-style`. A style with no value of an option gets the value from its base style, and the root style `.` is the base of each style.

        `configure` sets the default value of an option, and `map` sets values for some states, such as `active` or `disabled`. `lookup` gives the value that applies. A theme is a named set of styles, and `theme use` changes the theme of each themed widget.

        In ztk, CSS draws each widget. `configure` and `map` change the look through CSS for the options `-foreground`, `-background`, `-fieldbackground`, `-bordercolor`, `-borderwidth`, `-relief`, `-padding`, `-font`, and `-indicatorcolor`. ztk stores the other options for `lookup`. `layout` and `element create` change the look only through image elements: ztk draws each image element of a layout of the script over the widget. [Styling and themes](styling/) has the CSS of ztk.
    }
    difference {`configure`, `map`, and `lookup` change the look only for the options of the list above, through CSS. `layout` and `element create` change the look only through image elements.}
    difference {In `map`, a pair with more states wins over an earlier pair with fewer states. Tk 8.6.16 uses the first pair that matches.}
    difference {The themes `classic`, `default`, `clam`, and `alt` have the geometry of Tk on X11, and `default`, `clam`, and `alt` have the colors of the theme of that name of Tk. Their elements are those of `classic`: a `clam` button has no gradient. The theme `modern` and the themes of ztk, such as `ember`, have the look of ztk.}
    difference {The errors of `ttk::style` have the error code `NONE`, except the errors of a wrong count of arguments of `ttk::style`, `lookup`, `layout`, `theme`, and `element`. Tk 8.6.16 gives a code such as `TTK LOOKUP THEME` or `TCL WRONGARGS`.}
    difference {`configure STYLE` gives the options in the order of the script. Tk 8.6.16 gives them in another order.}
    difference {`layout` accepts each option of an element with no check. `element create` accepts an image spec with no image. Tk 8.6.16 gives an error for each one.}
    difference {The theme at the start is `ember`, and the theme at the start of Tk 8.6.16 on X11 is `default`, the parent of the other themes. So an element that `element create` makes while the current theme is `ember`, or another theme that Tk does not have, is an element of `default` too, and each built-in theme finds it. A second element of that name in `default` gives `Duplicate element`, as in Tk. A loop that makes an element of one name in each theme gives this error too when it makes such an element before the element of `default`. Such a loop has no error in the order of `theme names`, and none in Tk. A layout made in `ember` is only a layout of `ember`, so `clam` does not find it.}
    difference {`element options` gives an empty list for an element of the type `from` with a source of the built-in elements, such as `element create My.edge from default border`. Tk 8.6.16 gives the options of the source.}
    difference {Each built-in theme has the elements of `default`, so `element create label ...` in `clam` gives `Duplicate element label`. In Tk 8.6.16, `clam` has 22 elements of its own, and `label` is free there. A theme of `theme create` starts with no elements, as in Tk.}
    difference {`theme names` gives a new theme at the end of the list. Tk 8.6.16 gives a new theme at the start.}
    see {ttk::button ttk::label ttk::checkbutton {ttk::style configure} {ttk::style map} {ttk::style theme}}
    example {
        ttk::style configure Accent.TButton -foreground white -background #2563eb
        ttk::button .ok -text OK -style Accent.TButton
        ttk::style lookup Accent.TButton -foreground
    } white
    error {ttk::style} {wrong # args: should be "ttk::style option ?arg ...?"} {TCL WRONGARGS}
    error {ttk::style bogus} {bad command "bogus": must be configure, map, lookup, layout, theme, or element} {TCL LOOKUP INDEX command bogus}

    subcommand configure {
        synopsis {ttk::style configure STYLE}
        synopsis {ttk::style configure STYLE OPTION}
        synopsis {ttk::style configure STYLE OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the default values of the options of a style.}
        description {
            With no OPTION, gives a list of the options that the script set on STYLE and their values. With one OPTION, gives its value, or an empty string. With pairs, sets the values. The style `.` is the base of each style, so a value on `.` applies to each widget with no value of its own. An option name can be each name: ztk stores an unknown name for `lookup`.
        }
        returns {A list of options and values, a value, or an empty string.}
        see {{ttk::style lookup} {ttk::style map}}
        example {
            ttk::style configure Big.TLabel -font {Helvetica 18} -padding 4
            ttk::style configure Big.TLabel -padding
        } 4
        example {
            ttk::style configure . -foreground navy
            ttk::style lookup TLabel -foreground
        } navy
        error {ttk::style configure} {wrong # args: should be "ttk::style configure style ?-option ?value...??"} {TCL WRONGARGS}
    }
    subcommand map {
        synopsis {ttk::style map STYLE}
        synopsis {ttk::style map STYLE OPTION}
        synopsis {ttk::style map STYLE OPTION STATEMAP ?OPTION STATEMAP ...?}
        summary {Gives or sets the values of the options of a style for some states.}
        description {
            A STATEMAP is a list of pairs: a state spec and a value. A state spec is a list of state flags, each with an optional `!`, such as `active` or `{pressed !disabled}`. A widget in a state that matches a spec uses the value of that pair in place of the value of `configure`.

            With no OPTION, gives each option of the map and its state map. With one OPTION, gives its state map. With pairs, sets the state maps.
        }
        returns {A list, a state map, or an empty string.}
        see {{ttk::style configure} {ttk::style lookup}}
        example {
            ttk::style map Link.TButton -foreground {active blue disabled gray}
            list [ttk::style map Link.TButton -foreground] [ttk::style lookup Link.TButton -foreground disabled]
        } {{active blue disabled gray} gray}
        error {ttk::style map Bad.TButton -foreground {bogus blue}} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::style map Bad.TButton -foreground {active}} {State map must have an even number of elements} NONE
    }
    subcommand lookup {
        synopsis {ttk::style lookup STYLE OPTION ?STATE? ?DEFAULT?}
        summary {Gives the value of an option of a style that applies in a state.}
        description {
            Gives the value of OPTION for a widget of STYLE with the state flags of STATE, a list of flags. The value comes from `map` first, then from `configure`, then from the base styles. With no value, gives DEFAULT, or an empty string.
        }
        returns {A value.}
        see {{ttk::style configure} {ttk::style map}}
        example {
            ttk::style configure Warn.TLabel -foreground orange
            ttk::style map Warn.TLabel -foreground {disabled gray}
            list [ttk::style lookup Warn.TLabel -foreground] [ttk::style lookup Warn.TLabel -foreground disabled]
        } {orange gray}
        example {ttk::style lookup Nosuch.TLabel -nosuch {} none} none
        error {ttk::style lookup} {wrong # args: should be "ttk::style lookup style -option ?state? ?default?"} {TCL WRONGARGS}
    }
    subcommand layout {
        synopsis {ttk::style layout STYLE ?LAYOUT?}
        summary {Gives or sets the layout of the elements of a style.}
        description {
            A layout is a list of element names, each with options such as `-sticky`, `-side`, `-border`, and `-children`. With no LAYOUT, gives the layout of STYLE. With LAYOUT, checks it as Tk does and stores it. In ztk, CSS draws each part of a widget. Of a layout of the script, ztk draws only the image elements, over the widget: a node with `-side` takes its size from that edge, another node the rest, the `-sticky` of a node places its box in that part, and the `-sticky` of the element places the image in the box. An image that stretches keeps its corners of `-border` and fills its edges and its center with copies, and the children get the box less `-padding`. A layout that the script sets gives the requested size of a widget of the style when ztk knows the size of each of its elements: an image element (the size of its image), `border` (the padding `-borderwidth`), `padding` (the padding `-padding`), and `null`. The `-children` of a layout can be 100 levels deep, and a deeper layout is an error. The sizes add as in Tk: the widths of the elements with `-side left` or `right`, and the heights of the elements with `-side top` or `bottom`.
        }
        returns {A layout, or an empty string.}
        see {{ttk::style element}}
        example {
            ttk::style layout Plain.TButton {Button.label -sticky nswe}
            ttk::style layout Plain.TButton
        } {Button.label -sticky nswe}
        error {ttk::style layout Nosuch} {Layout Nosuch not found} {TTK LOOKUP LAYOUT Nosuch}
        error {ttk::style layout Empty.TEntry {Entry.field -children {}}} {Invalid -children value} NONE
        error {ttk::style layout} {wrong # args: should be "ttk::style layout name ?spec?"} {TCL WRONGARGS}
    }
    subcommand theme {
        synopsis {ttk::style theme names}
        synopsis {ttk::style theme use ?THEME?}
        synopsis {ttk::style theme create THEME ?-parent PARENT? ?-settings SCRIPT?}
        synopsis {ttk::style theme styles ?THEME?}
        summary {Lists, changes, and makes the themes.}
        description {
            `names` gives the name of each theme: `clam`, `alt`, `default`, and `classic` of Tk, `ember`, the other themes of ztk, and `modern`, and the themes of the script. `use` with no THEME gives the current theme: `ember` at the start, the default look of ztk. With THEME, it makes THEME the theme of each themed widget. `styles` (Tcl 9.1) gives the styles that THEME and its parents set or lay out, of the current theme with no THEME.

            `create` makes a new theme with the styles of PARENT, or of the theme `default` with no PARENT. `settings THEME SCRIPT` runs SCRIPT with THEME as the current theme of the `ttk::style` commands, so a `configure` in it changes the styles of THEME.
        }
        returns {A list of names, a name, or an empty string.}
        see {{ttk::style configure}}
        example {ttk::style theme use} ember
        example {
            ttk::style theme create mine -parent default
            ttk::style theme settings mine {ttk::style configure TLabel -foreground green}
            ttk::style theme use mine
            set fg [ttk::style lookup TLabel -foreground]
            ttk::style theme use default
            set fg
        } green
        error {ttk::style theme use nosuch} {theme "nosuch" doesn't exist} {TTK LOOKUP THEME nosuch} -tcl 8.6
        error {ttk::style theme use nosuch} {theme "nosuch" does not exist} {TTK LOOKUP THEME nosuch} -tcl 9.1
        example {expr {"TButton" in [ttk::style theme styles default]}} 1 -tcl 9.1
        error {ttk::style theme styles nosuch} {theme "nosuch" does not exist} {TTK LOOKUP THEME nosuch} -tcl 9.1
        error {ttk::style theme create default} {Theme default already exists} NONE
        error {ttk::style theme bogus} {bad command "bogus": must be create, names, settings, or use} {TCL LOOKUP INDEX command bogus} -tcl 8.6
        error {ttk::style theme bogus} {bad command "bogus": must be create, names, settings, styles, or use} {TCL LOOKUP INDEX command bogus} -tcl 9.1
        option -parent {
            type {string}
            summary {Sets the theme whose styles the new theme starts with.}
        }
        option -settings {
            type {script}
            summary {Sets the script that sets the styles of the new theme.}
        }
    }
    subcommand element {
        synopsis {ttk::style element names}
        synopsis {ttk::style element options ELEMENT}
        synopsis {ttk::style element create NAME TYPE ?ARG ...?}
        summary {Lists the elements, gives their options, and makes new elements.}
        description {
            An element is a part of the layout of a widget, such as `label`, `border`, or `Checkbutton.indicator`. Each theme has its own elements, so two themes can have an element of one name. `names` gives the elements of the current theme, without those of its parents. `options` gives the options of an element, or an empty list for an element that does not exist.

            `create` makes an element of TYPE `image` or `from` in the current theme. In the script of `ttk::style theme settings` or of `theme create -settings`, the current theme is the theme of that command. A name that the theme has already is an error. `from THEME ?ELEMENT?` copies the element ELEMENT of THEME, or the element NAME with no ELEMENT. In ztk, CSS draws each part of a widget, so only an element of the type `image`, or a copy of one with `from`, changes the look, in a layout of the script.

            A layout finds an element by its name. For `A.B.E`, the current theme looks for `A.B.E`, then `B.E`, then `E`. When the theme has none of them, each parent theme does the same.
        }
        returns {A list, or an empty string.}
        see {{ttk::style layout}}
        example {
            ttk::style element options Button.label
        } {-compound -space -text -font -foreground -underline -width -anchor -justify -wraplength -embossed -image -stipple -background}
        example {
            ttk::style element create My.field from default
            expr {"My.field" in [ttk::style element names]}
        } 1
        example {
            image create photo day -width 10 -height 12
            image create photo night -width 30 -height 5
            foreach {theme img} {day day night night} {
                ttk::style theme create $theme
                ttk::style theme settings $theme "
                    ttk::style element create Card image $img
                    ttk::style layout Card.TLabel {Card -sticky nswe}
                "
            }
            ttk::label .c -style Card.TLabel
            pack .c
            ttk::style theme use night
            update
            set size [list [winfo reqwidth .c] [winfo reqheight .c]]
            ttk::style theme use default
            set size
        } {30 5}
        error {ttk::style element create border from default} {Duplicate element border} {TTK REGISTER_ELEMENT DUPE}
        error {ttk::style element create My.x bogus} {No such element type bogus} NONE
        error {ttk::style element bogus} {bad command "bogus": must be create, names, or options} {TCL LOOKUP INDEX command bogus}
    }
}
