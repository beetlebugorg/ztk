# SPDX-License-Identifier: BSD-2-Clause
# Writes ember.css from spec.tcl: the variables of each palette, the base
# sizes from the tokens, and the rules of each widget.
source [file join [file dirname [info script]] spec.tcl]


namespace eval theme {}
proc theme::vars {scheme} {
    set out ""
    dict for {k v} [dict get $::spec::palette $scheme] { append out "  --$k: $v;\n" }
    # The names of the modern theme that the widgets use.
    foreach {m r} {border line field-bg field accent-hover accent focus-ring focus warning warn knob surface} {
        append out "  --$m: [dict get $::spec::palette $scheme $r];\n"
    }
    return $out
}
proc theme::text {} {
    set sp $::spec::space; set rd $::spec::radius; set ln $::spec::lines
    set c "/* Ember: written by theme.tcl from spec.tcl. Do not edit. */\n"
    append c ":root {\n[theme::vars light]"
    dict for {k v} $sp { append c "  --space-$k: ${v}px;\n" }
    append c "  --radius: [dict get $rd m]px;\n}\n"
    append c "@media (prefers-color-scheme: dark) {\n  :root {\n[theme::vars dark]  }\n}\n"
    set pad "[dict get $sp 1]px [dict get $sp 3]px"
    set m [dict get $rd m]px
    append c "Button, Entry, Spinbox, TCombobox, Menubutton { padding: $pad; border-radius: $m; border-width: [dict get $ln line]px; transition: all 120ms ease; }\n"
    append c "TButton, TMenubutton, TCombobox, TCheckbutton, TRadiobutton { margin: 0; }\n"
    append c "TCombobox { padding: $pad; }\n"
    append c "Button { outline: [dict get $ln ring]px solid var(--ring); outline-offset: 0; }\n"
    append c "Entry:focus, Spinbox:focus, TCombobox:focus { outline: 1px solid var(--focus); outline-offset: 0; }\n"
    append c "Button:focus { outline: [dict get $ln focus]px solid var(--focus); }\n"
    append c "Checkbutton::indicator { border-radius: [dict get $rd s]px; }\n"
    append c "Frame.panel { border: [dict get $ln line]px solid var(--line); border-radius: [dict get $rd m]px; }\n"
    append c "Frame.panel Label, Frame.panel Checkbutton, Frame.panel Radiobutton, Frame.panel Frame { background-color: transparent; }\n"
    append c "Label.badge { padding: $pad; border: [dict get $ln line]px solid var(--line); border-radius: [dict get $rd full]px; }\n"
    # One tab for the whole UI: the folder tab. It is part of the page under
    # it: the fill and the line of the page, open at the bottom, and 1 px
    # down over the line of the page. Label.tab and the selected tab of a
    # notebook use these same declarations (check.tcl: tabs).
    set ::theme::folder "background-color: var(--surface); color: var(--fg); font-weight: [lindex [dict get $::spec::type heading] 1]; border-width: [dict get $ln line]px [dict get $ln line]px 0 [dict get $ln line]px; border-style: solid; border-color: var(--line); border-radius: [dict get $rd m]px [dict get $rd m]px 0 0; padding: [dict get $sp 1]px [dict get $sp 3]px; box-shadow: none; corner-flare: [dict get $rd flare]px;"
    append c "Label.tab { $::theme::folder }\n"
    # The ring of the sample tab flares around the same center as the line:
    # radius flare - ring, into the top of the ring of the panel (ring + line
    # above the bottom of the tab).
    set rp [dict get $::spec::lines ring-panel]
    append c "Frame.tabw { background-color: var(--ring); border-radius: [dict get $rd l]px [dict get $rd l]px 0 0; corner-flare: [expr {[dict get $rd flare] - $rp}]px [expr {$rp + [dict get $ln line]}]px; }\n"
    set s2 [dict get $sp 1]px; set s3 [dict get $sp 2]px
    append c "Radiobutton.segmented { padding: $pad; border-width: [dict get $ln line]px; border-radius: 0; }\n"
    append c "TNotebook::tab, TNotebook::tab-hover, TNotebook::tab-disabled { padding: [dict get $sp 1]px [dict get $sp 3]px; font-weight: [lindex [dict get $::spec::type heading] 1]; border: [dict get $ln line]px solid transparent; border-bottom-width: 0; margin-bottom: -[dict get $ln line]px; }\n"
    append c "TNotebook::tab-selected { $::theme::folder margin-bottom: -[dict get $ln line]px; }\n"
    append c "TNotebook::indicator { background-color: transparent; }\n"
    # Text and groups show the color of what they sit on.
    append c "Label, TLabel, Message, Labelframe, TLabelframe, TPanedwindow, Panedwindow { background-color: transparent; }\n"
    append c "Labelframe, TLabelframe { border: [dict get $ln line]px solid var(--line); border-radius: [dict get $rd m]px; padding: [dict get $sp 3]px; }\n"
    append c "Labelframe::label, TLabelframe::label { font-weight: [lindex [dict get $::spec::type heading] 1]; font-size: [lindex [dict get $::spec::type heading] 0]px; padding: 0 [dict get $sp 1]px [dict get $sp 2]px [dict get $sp 1]px; }\n"
    append c "Menubutton, TMenubutton { padding: [dict get $sp 1]px [dict get $sp 5]px [dict get $sp 1]px [dict get $sp 3]px; }\n"
    # A menu: a panel that floats. Its ring sets it off; it has no blur.
    append c "Menu { border: [dict get $ln line]px solid var(--line); border-radius: [dict get $rd m]px; padding: [dict get $sp 1]px; box-shadow: 0 0 0 [dict get $ln ring-panel]px var(--ring); }\n"
    append c "Menu::item, Menu::item-active { padding: [dict get $sp 1]px [dict get $sp 3]px; border-radius: [dict get $rd s]px; }\n"
    append c "Canvas { border: [dict get $ln line]px solid var(--line); border-radius: [dict get $rd m]px; }\n"
    append c "Panedwindow::sash-active, TPanedwindow::sash-active { border-radius: [dict get $rd s]px; }\n"
    # A notebook shows the color of what it sits on, as a frame does.
    append c "TNotebook { background-color: transparent; }\n"
    append c "TNotebook TFrame { background-color: var(--surface); }\n"
    # The first tab is space.5 in from the edge of the page, as each tab of
    # the UI: room for the corner of the page and the flare of the tab.
    append c "TNotebook::tabs { padding: 0 [dict get $sp 5]px; }\n"
    append c "Listbox::item, TCombobox::item, TCombobox::item-active { padding: $s2 $s3; }\nTreeview::item, Treeview::heading { padding: $s2 $s3; }\n"
    append c "Listbox, Text, Treeview { padding: $s2; border-radius: $m; border-width: [dict get $ln line]px; }\n"
    append c "Listbox::selection, Treeview::selection, Treeview::hover, TCombobox::item-active { border-radius: [dict get $rd s]px; }\n"
    append c "Label.h { font-weight: bold; }\nLabel.field, Label.hint { color: var(--muted); }\nFrame.rule { background-color: var(--rule); }\n"
    foreach id $::spec::widgets {
        foreach {state part sel props} [dict get $::spec::w($id) rules] {
            set body ""
            dict for {p v} $props { append body " $p: [::spec::cssValue $p $v];" }
            append c "$sel {$body }\n"
        }
    }
    return $c
}
set f [open [file join [file dirname [info script]] ember.css] w]; puts -nonewline $f [theme::text]; close $f
