# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Writes ember.css from spec.tcl: the variables of each palette, the base
# sizes from the tokens, and the rules of each widget. Each size in a rule
# comes from a token through `sp`, `rd`, or `ln`, never as a raw number.
# Run: ztcl --allow file,channels --tclsh theme.tcl
source [file join [file dirname [info script]] spec.tcl]

namespace eval theme {
    variable css ""
    # The declarations of the folder tab (see `folder` below).
    variable folder ""
}

# The tokens in CSS pixels: a step of the space scale, a radius, a line.
proc theme::sp {step} { return [dict get $::spec::space $step]px }
proc theme::rd {name} { return [dict get $::spec::radius $name]px }
proc theme::ln {name} { return [dict get $::spec::lines $name]px }
# The size and the weight of the heading type.
proc theme::headingSize {} { return [lindex [dict get $::spec::type heading] 0]px }
proc theme::headingWeight {} { return [lindex [dict get $::spec::type heading] 1] }

# Adds one rule: a selector and its declarations, each a "property: value".
proc theme::rule {selector args} {
    variable css
    append css "$selector { [join $args {; }]; }\n"
}

# The variables of one scheme: each color of the palette, then the names
# of the modern theme that the widgets read, mapped to Ember colors.
proc theme::vars {scheme {more 0}} {
    set palette [dict get $::spec::palette $scheme]
    if {$more} { set palette [dict merge $palette [dict get $::spec::more $scheme]] }
    set out ""
    dict for {name color} $palette { append out "  --$name: $color;\n" }
    foreach {modern ember} {
        border line  field-bg field  accent-hover accent  focus-ring focus
        warning warn  knob surface
    } {
        append out "  --$modern: [dict get $palette $ember];\n"
    }
    return $out
}

proc theme::root {} {
    variable css
    append css "/* Ember: written by theme.tcl from spec.tcl. Do not edit. */\n"
    append css ":root {\n[vars light]"
    dict for {step px} $::spec::space { append css "  --space-$step: ${px}px;\n" }
    append css "  --radius: [rd m];\n}\n"
    append css "@media (prefers-color-scheme: dark) {\n  :root {\n[vars dark]  }\n}\n"
    # More contrast: the palette of spec::more (theme::more has the rules).
    append css "@media (prefers-contrast: more) {\n  :root {\n[vars light 1]  }\n}\n"
    append css "@media (prefers-color-scheme: dark) and (prefers-contrast: more) {\n  :root {\n[vars dark 1]  }\n}\n"
    # Each corner of Ember is smooth: a superellipse in place of the arc.
    append css "* { corner-shape: squircle; }\n"
}

proc theme::controls {} {
    set pad "[sp 1] [sp 3]"
    rule "Button, Entry, Spinbox, TCombobox, Menubutton" "padding: $pad" "border-radius: [rd m]" "border-width: [ln line]" "transition: all 120ms ease"
    rule "TButton, TMenubutton, TCombobox, TCheckbutton, TRadiobutton" "margin: 0"
    rule TCombobox "padding: $pad"
    rule Button "outline: [ln ring] solid transparent" "outline-offset: 0"
    # The ring has its place and its size at rest, and only its color changes.
    # A field shows its focus on its line and 1 px inside it, so it keeps its size.
    rule "Entry, Spinbox, TCombobox" "outline: [ln line] solid transparent" "outline-offset: -2px"
    rule Checkbutton::indicator "border-radius: [rd s]"
    rule Frame.panel "border: [ln line] solid var(--line)" "border-radius: [rd m]"
    rule "Frame.panel Label, Frame.panel Checkbutton, Frame.panel Radiobutton, Frame.panel Frame" "background-color: transparent"
    # A badge is flat: a fact, not an action. It keeps the space of a control.
    rule Badge "padding: $pad" "border-width: 0" "border-radius: [rd full]" \
        "font-size: [lindex [dict get $::spec::type caption] 0]px" "font-weight: [headingWeight]"
}

# One tab for the whole UI: the folder tab. It is part of the page under
# it: the fill and the line of the page, open at the bottom, and 1 px
# down over the line of the page. Label.tab and the selected tab of a
# notebook use these same declarations (check.tcl: tabs).
proc theme::tabs {} {
    variable folder
    set folder [join [list \
        "background-color: var(--surface)" "color: var(--fg)" "font-weight: [headingWeight]" \
        "border-width: [ln line] [ln line] 0 [ln line]" "border-style: solid" "border-color: var(--line)" \
        "border-radius: [rd m] [rd m] 0 0" "padding: [sp 1] [sp 3]" "box-shadow: none" \
        "corner-flare: [rd flare]"] {; }]
    rule Label.tab $folder
    # The sample tab stands in its ring, which hides the line of the panel
    # under it: its flare is as wide as the ring, so that the flare meets
    # the line of the panel at the outer edge of the ring (Q323).
    set ringw [dict get $::spec::lines ring-panel]
    rule Label.tab "corner-flare: [expr {max($ringw, [dict get $::spec::radius flare])}]px"
    # The ring of the sample tab flares around the same center as the line:
    # radius flare - ring, into the top of the ring of the panel (ring +
    # line above the bottom of the tab).
    set ring [dict get $::spec::lines ring-panel]
    set flare [expr {max([dict get $::spec::radius flare] - $ring, 0)}]px
    set below [expr {$ring + [dict get $::spec::lines line]}]px
    rule Frame.tabw "background-color: var(--ring)" "border-radius: [rd l] [rd l] 0 0" "corner-flare: $flare $below"
    rule Radiobutton.segmented "padding: [sp 1] [sp 3]" "border-width: [ln line]" "border-radius: 0"
    rule "TNotebook::tab, TNotebook::tab-hover, TNotebook::tab-disabled" "padding: [sp 1] [sp 3]" "font-weight: [headingWeight]" \
        "border: [ln line] solid transparent" "border-bottom-width: 0" "margin-bottom: -[ln line]"
    rule TNotebook::tab-selected $folder "margin-bottom: -[ln line]"
    rule TNotebook::indicator "background-color: transparent"
}

proc theme::groups {} {
    # Text and groups show the color of what they sit on.
    rule "Label, TLabel, Message, Labelframe, TLabelframe, TPanedwindow, Panedwindow" "background-color: transparent"
    # A toast and a banner are not plain text: they keep a box of their
    # own. A toast floats as a menu does: the fill of a panel, its line,
    # and its ring, with no blur. A banner states a warning in the colors
    # of a warning badge.
    rule Label.toast "background-color: var(--surface)" "color: var(--fg)" "border: [ln line] solid var(--line)" \
        "border-radius: [rd m]" "padding: [sp 2] [sp 3]" "box-shadow: 0 0 0 [ln ring-panel] var(--ring)"
    rule Frame.banner "background-color: var(--warn)" "border: [ln line] solid var(--line)" "border-radius: [rd m]" \
        "padding: [sp 2] [sp 3]" "box-shadow: none"
    rule "Frame.banner > Label" "color: var(--warn-fg)"
    rule "Labelframe, TLabelframe" "border: [ln line] solid var(--line)" "border-radius: [rd m]" "padding: [sp 3]"
    rule "Labelframe::label, TLabelframe::label" "font-weight: [headingWeight]" "font-size: [headingSize]" "padding: 0 [sp 1] [sp 2] [sp 1]"
    rule "Menubutton, TMenubutton" "padding: [sp 1] [sp 5] [sp 1] [sp 3]"
    # A menu: a panel that floats. Its ring sets it off; it has no blur.
    rule Menu "border: [ln line] solid var(--line)" "border-radius: [rd m]" "padding: [sp 1]" "box-shadow: 0 0 0 [ln ring-panel] var(--ring)"
    rule "Menu::item, Menu::item-active" "padding: [sp 1] [sp 3]" "border-radius: [rd s]"
    # The list of a combobox is a menu: the corners of the field, and the
    # line, the padding, and the ring of a menu. On a phone it is a sheet
    # on the bottom edge, round at the top only.
    variable css
    append css "/* The list of a combobox as a menu: the same corners as the field. */\n"
    rule TCombobox::sheet "border-radius: [rd m] [rd m] 0 0"
    rule TCombobox::popdown "border: [ln line] solid var(--line)" "border-radius: [rd m]" "padding: [sp 1]" "box-shadow: 0 0 0 [ln ring-panel] var(--ring)"
    # No border width: a canvas has the size of its -width and -height,
    # as in Tk. A canvas with -borderwidth gets the line color.
    rule Canvas "border-color: var(--line)" "border-radius: [rd m]"
    rule "Panedwindow::sash-active, TPanedwindow::sash-active" "border-radius: [rd s]"
    # A notebook shows the color of what it sits on, as a frame does.
    rule TNotebook "background-color: transparent"
    rule "TNotebook TFrame" "background-color: var(--surface)"
    # The first tab is space.5 in from the edge of the page, as each tab of
    # the UI: room for the corner of the page and the flare of the tab.
    rule TNotebook::tabs "padding: 0 [sp 5]"
}

proc theme::lists {} {
    set item "[sp 1] [sp 2]"
    rule "Listbox::item, TCombobox::item, TCombobox::item-active" "padding: $item"
    rule "Treeview::item, Treeview::heading" "padding: $item"
    rule "Listbox, Text, Treeview" "padding: [sp 1]" "border-radius: [rd m]" "border-width: [ln line]"
    rule Terminal "padding: [sp 2] [sp 3]" "border-radius: [rd m]" "border-width: [ln line]"
    rule "Listbox::selection, Treeview::selection, Treeview::hover, TCombobox::item-active" "border-radius: [rd s]"
}

# The classes of the sample window of the cover.
proc theme::sample {} {
    rule Label.h "font-weight: bold"
    rule "Label.field, Label.hint" "color: var(--muted)"
    rule Frame.rule "background-color: var(--rule)"
}

# The state rules of each widget page of the spec.
proc theme::widgets {} {
    foreach id $::spec::widgets {
        foreach {state part selector props} [dict get $::spec::w($id) rules] {
            set decls {}
            dict for {p v} $props { lappend decls "$p: [::spec::cssValue $p $v]" }
            rule $selector {*}$decls
        }
    }
}

# One inset for each card (Q263), and the start of a slider and of the
# page of a notebook at the content edge.
proc theme::cards {} {
    variable css
    append css "\n/* One inset for each card (Q263): a widget adds no outer inset of its
   own, and the container pads. The label of a labelframe starts at the
   edge of its frame; a notebook, its row of tabs, and a check or radio
   button start at the content edge of their container. */\n"
    rule "Labelframe::label, TLabelframe::label" "padding-left: 0" "padding-right: 0"
    rule TNotebook "padding: 0"
    rule TNotebook::tabs "padding: 0"
    rule "TCheckbutton, TRadiobutton" "padding-left: 0" "background-color: transparent"
    append css "\n/* The slider starts its trough at the content edge, as a progressbar.
   The first tab stands on the left edge of the page, so that corner of
   the page is square. */\n"
    rule "Scale, TScale" "padding-left: 0" "padding-right: 0"
    rule TNotebook::client "border-radius: 0 [rd m] [rd m] [rd m]"
}

# A touch screen: each control and each row of a list is at least the
# height of spec::touch.
proc theme::touch {} {
    variable css
    set h $::spec::touch
    append css "\n/* A touch screen (docs/dev/mobile-widgets.md): each control and each row
   of a list is at least $h high, the smallest target of a finger in the
   Human Interface Guidelines of Apple. A desktop keeps its sizes. */
@media (pointer: coarse) {
  Button, TButton, Menubutton, TMenubutton,
  Entry, TEntry, Spinbox, TSpinbox, TCombobox,
  Checkbutton, TCheckbutton, Radiobutton, TRadiobutton { min-height: ${h}px; }
  Listbox::item, Treeview::item, TCombobox::item { min-height: ${h}px; }
}\n"
}

# The bar of ztk::titlebar: about the height of the title bar of the
# system. It pads its widgets by one step and two, and its controls are
# one step of 24 high with no padding above and below. It shows the material of the title bar of
# the system where the backend has one, so each frame in it shows what is
# under it. A tool button there has a soft fill and no line, as the
# buttons of a toolbar of the system.
proc theme::titlebar {} {
    variable css
    append css "\n/* The bar of ztk::titlebar (tools/guide/theme.tcl, titlebar). */\n"
    rule Titlebar "padding: [sp 1] [sp 2]" "backdrop: titlebar"
    rule "Titlebar Frame, Titlebar TFrame" "background-color: transparent"
    rule "Titlebar Button, Titlebar Entry, Titlebar Spinbox, Titlebar TCombobox, Titlebar Menubutton" "padding: 0 [sp 3]" "min-height: [sp 5]"
    rule "Titlebar Label, Titlebar TLabel" "padding: 0 [sp 1]"
    rule "Titlebar Toolbutton" "background-color: var(--track)" "border-color: transparent" "box-shadow: none" "outline-color: transparent" "padding: 0 [sp 1]" "border-radius: [rd m]"
    rule "Titlebar Toolbutton:hover" "border-color: var(--accent)"
    rule "Titlebar Toolbutton:focus-visible" "outline-color: var(--focus)"
}

# The frame that ztk draws for a window with no frame of the system
# (Wayland with no server frame, the headless pictures of the docs): the
# bar of the windows of the site, with the title in the middle and plain
# buttons on the right. The close button turns to the danger color.
proc theme::frame {} {
    variable css
    append css "\n/* The frame that the core draws (tools/guide/theme.tcl, frame). */\n"
    rule ":root::titlebar, Toplevel::titlebar" "color: var(--fg)" "background-color: var(--bar)" "border-style: solid" \
        "border-color: var(--bar-line)" "border-width: 0 0 [ln line] 0" "padding: [sp 1] [sp 2]" "font-weight: [headingWeight]" "min-height: 30px"
    rule ":root::titlebar-button, Toplevel::titlebar-button" "color: var(--bar-fg)" "background-color: transparent" "border-radius: [rd m]"
    rule ":root::titlebar-button-hover, Toplevel::titlebar-button-hover" "color: var(--fg)" "background-color: var(--track)" "border-radius: [rd m]"
    rule ":root::titlebar-close-hover, Toplevel::titlebar-close-hover" "color: var(--danger-fg)" "background-color: var(--danger)" "border-radius: [rd m]"
}

# More contrast: a press shows as the inverse fill, not only as a shade.
# It comes after the rules of the controls, so it wins over their press.
proc theme::more {} {
    variable css
    append css "@media (prefers-contrast: more) {\n"
    append css "  Button:active, Button.primary:active, Button:default:active, Button.danger:active, Menubutton:active, TMenubutton:active { background-color: var(--fg); color: var(--control); }\n}\n"
}

proc theme::text {} {
    variable css ""
    root
    controls
    tabs
    groups
    lists
    sample
    widgets
    cards
    titlebar
    frame
    touch
    more
    return $css
}

# check.tcl sets theme_no_write to read the texts with no write.
if {![info exists ::theme_no_write]} {
    set f [open [file join [file dirname [info script]] .. .. src themes ember.css] w]
    puts -nonewline $f [theme::text]
    close $f
}

# The palette of the docs sites (spec::site): a role of the palette gives
# its color, and a raw color stays. The three blocks follow the scheme
# rules of site.css: the system scheme, and the choice of the reader.
proc theme::siteVars {scheme} {
    set pal [dict get $::spec::palette $scheme]
    set out ""
    dict for {var v} [dict get $::spec::site $scheme] {
        if {[dict exists $pal $v]} { set v [dict get $pal $v] }
        append out "  --$var: $v;\n"
    }
    return $out
}

proc theme::site {} {
    set css "/* Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause\n * The docs sites of ztcl and ztk in Ember. tools/guide/theme.tcl of ztk\n * writes it from tools/guide/spec.tcl. Do not edit. */\n"
    append css ":root {\n[siteVars light]}\n"
    append css "@media (prefers-color-scheme: dark) {\n  :root:not(\[data-theme=\"light\"\]) {\n[siteVars dark]  }\n}\n"
    append css ":root\[data-theme=\"dark\"\] {\n[siteVars dark]}\n"
    # The main action of a page is green, as the default button of a view.
    append css ".btn.primary { background: var(--safe); color: var(--safe-ink); }\n"
    append css ".btn.primary:hover { background: var(--safe-strong); color: var(--safe-ink); }\n"
    # The Run button of a playground is its main action too.
    append css "button#run { background: var(--safe); color: var(--safe-ink); }\n"
    append css "button#run:hover { background: var(--safe-strong); }\n"
    append css [siteFrames]
    return $css
}

# The frames of the site in the layout of the guide: crisp lines, the
# corners of the radius scale, and no soft shadow. The switch of the
# hero gallery is a row of folder tabs on its panel, as Label.tab and
# the selected tab of a notebook.
proc theme::siteFrames {} {
    set m [rd m]
    set line "[ln line] solid var(--line)"
    set css ""
    append css ":root { --frame-r: $m; --sp-1: [sp 1]; --sp-2: [sp 2]; --sp-3: [sp 3]; --sp-4: [sp 4]; --sp-5: [sp 5]; }\n"
    append css ".card, .codecard, .feature, .stage, .install, .shot img { border-radius: var(--frame-r); box-shadow: none; }\n"
    append css ".hg-tabs { justify-content: flex-start; gap: [sp 1]; margin: 0 0 0 [sp 5]; position: relative; z-index: 1; }\n"
    append css ".hg-tabs label { padding: [sp 1] [sp 3]; border: $line; border-color: transparent; border-bottom: 0; border-radius: $m $m 0 0; font: 700 13px/1 var(--sans); color: var(--text-3); }\n"
    append css ".hg-tabs label:hover { color: var(--text); }\n"
    foreach k {w d i a} {
        lappend on "#hg-$k:checked ~ .hg-tabs label\[for=\"hg-$k\"\]"
    }
    append css "[join $on {, }] { background: var(--surface); color: var(--text); border-color: var(--line); margin-bottom: -[ln line]; }\n"
    append css ".hg-slide { background: var(--surface); border: $line; border-radius: $m; }\n"
    return $css
}

if {![info exists ::theme_no_write]} {
    set f [open [file join [file dirname [info script]] .. .. docs site ember.css] w]
    puts -nonewline $f [theme::site]
    close $f
}
