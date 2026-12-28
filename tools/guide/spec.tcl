# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Ember: the design spec of ztk in one place. The theme (ember.css), the
# pictures, and the style guide (letter and poster PDFs) all come from it.
# Each value is a token; a widget names tokens and never a raw value.

namespace eval spec {}

# The docs sites of ztcl and ztk in Ember: each variable of
# docs/site/site.css, as a role of the palette or as a color of the site
# alone (code tokens, the strong accent). theme.tcl writes
# docs/site/ember.css from it, and the sites load it after site.css. The
# lines of the sites are lighter than the roles `rule` and `off-line`, which
# mark the edge of a widget and need a contrast of 3:1.
set spec::site {
    light {
        bg bg bg-soft off-bg bg-deep #e2e0da surface surface code-bg off-bg
        text fg text-2 #34363a text-3 muted sib muted
        line #e2e0da line-strong #c9c7c0
        accent accent accent-strong #7f2a0b accent-soft ring accent-ink accent-fg
        ink-bar fg ink-bar-text surface bar-muted off-fg
        warn #8a4600 warn-soft #f6e6c8
        tok-kw accent tok-str #6b4a14 tok-var #34363a tok-com muted tok-num #6b4a14
        safe safe safe-strong #24552d safe-ink safe-fg
    }
    dark {
        bg bg bg-soft field bg-deep #3a3b40 surface surface code-bg field
        text fg text-2 #c9cac6 text-3 #a9aaa6 sib muted
        line #2a2b2f line-strong #3a3b40
        accent accent accent-strong #f7c39c accent-soft ring accent-ink accent-fg
        ink-bar field ink-bar-text fg bar-muted off-fg
        warn warn warn-soft #2e2617
        tok-kw accent tok-str #dcc08e tok-var #c9cac6 tok-com muted tok-num #dcc08e
        safe safe safe-strong #9ad3a5 safe-ink safe-fg
    }
}

# The colors of each role, light and dark.
set spec::palette {
    light {
        bg #ecebe6 surface #f6f5f1 control #ffffff fg #1c1d1f muted #585b61
        line #85827b rule #8e866f field #ffffff
        accent #a3360e accent-fg #ffffff focus #a3360e ring #e4d8cf
        warn #f0c24b warn-fg #1c1d1f danger #b42318 danger-fg #ffffff safe #2f6b3a safe-fg #ffffff
        off-fg #6c6963 off-bg #f0efeb off-line #8e8a7b
        shade rgba(70,35,15,0.14) shade-press rgba(70,35,15,0.21)
        shade-accent rgba(50,10,0,0.39) shade-accent-press rgba(50,10,0,0.49)
        shade-field rgba(70,35,15,0.11) shade-warn rgba(90,60,0,0.25)
        shade-safe rgba(0,40,10,0.39) shade-safe-press rgba(0,40,10,0.49)
        shade-danger rgba(70,0,0,0.39) shade-danger-press rgba(70,0,0,0.49)
        track rgba(28,29,31,0.07) thumb rgba(28,29,31,0.38) thumb-press rgba(28,29,31,0.60)
        bar #ece6d6 bar-line #b5ab96 bar-fg #5c574d
    }
    dark {
        bg #131416 surface #17181b control #17181b fg #e7e7e3 muted #9c9d99
        line #73767c rule #61646d field #1a1b1e
        accent #f2a36c accent-fg #131416 focus #f2a36c ring #3a2618
        warn #e6b84a warn-fg #131416 danger #f08a7e danger-fg #131416 safe #7cc48a safe-fg #131416
        off-fg #96938d off-bg #1a1b1e off-line #64666f
        shade rgba(0,0,0,0.53) shade-press rgba(0,0,0,0.60)
        shade-accent rgba(120,50,10,0.42) shade-accent-press rgba(120,50,10,0.53)
        shade-field rgba(0,0,0,0.49) shade-warn rgba(110,70,0,0.35)
        shade-safe rgba(10,60,20,0.42) shade-safe-press rgba(10,60,20,0.53)
        shade-danger rgba(120,20,10,0.42) shade-danger-press rgba(120,20,10,0.53)
        track rgba(231,231,227,0.08) thumb rgba(231,231,227,0.40) thumb-press rgba(231,231,227,0.62)
        bar #2d2a23 bar-line #555046 bar-fg #9d9687
    }
}

# More contrast: the colors of each role that change when the system asks
# for more contrast (prefers-contrast: more, the high-contrast setting of
# the platform). Text has 7:1 and lines, edges, and the focus ring 3:1
# (spec::checks_more). The roles that this list does not name keep their
# value of spec::palette.
set spec::more {
    light {
        bg #ffffff surface #ffffff control #ffffff fg #000000 muted #2e2f33
        line #3a3b40 rule #8a8a8a field #ffffff
        accent #7f2a0b accent-fg #ffffff focus #7f2a0b ring #3a3b40
        warn-fg #000000 danger #8f1b12 danger-fg #ffffff safe #1f4a28 safe-fg #ffffff
        off-fg #45433f off-bg #f0efeb off-line #5c5a55
        bar #ffffff bar-line #3a3b40 bar-fg #2e2f33
    }
    dark {
        bg #000000 surface #000000 control #000000 fg #ffffff muted #d8d8d4
        line #c9cac6 rule #6b6b6b field #000000
        accent #ffb07a accent-fg #000000 focus #ffb07a ring #c9cac6
        warn-fg #000000 danger #ff9c90 danger-fg #000000 safe #8fe09c safe-fg #000000
        off-fg #bdbab3 off-bg #0d0d0d off-line #9a9a9a
        bar #000000 bar-line #c9cac6 bar-fg #d8d8d4
    }
}

# The pairs of the palette of more contrast that the guide checks.
set spec::checks_more {
    {fg bg 7} {fg surface 7} {muted surface 7} {accent-fg accent 7}
    {danger-fg danger 7} {warn-fg warn 7} {safe-fg safe 7} {fg control 7}
    {off-fg off-bg 7} {off-fg surface 7} {fg bar 7} {bar-fg bar 7} {fg rule 4.5}
    {accent surface 3} {line surface 3} {focus surface 3} {danger surface 3}
    {safe surface 3} {rule surface 3} {off-line off-bg 3} {bar-line bar 3}
}

# What each role is for, and the pairs whose contrast the guide checks
# (text 4.5:1, lines and parts of controls 3:1).
set spec::roles {
    bg        "The window behind the panels."
    surface   "Panels and cards."
    control   "The fill of a button: white in light mode, on the paper of a panel."
    fg        "Text and icons."
    muted     "Field labels, hints, and secondary text."
    line      "The 1 px edge of each control and panel."
    rule      "Separator lines inside a panel."
    field     "The inside of a field where you type."
    accent    "Focus, checks, selection, and the hover line."
    accent-fg "Text on the accent."
    focus     "The ring of the control that has the keyboard, and the line of a field with the focus."
    ring      "The quiet ring around panels. A control has no ring at rest."
    warn      "Badges that ask for attention."
    danger    "Errors and actions that delete."
    danger-fg "Text on the danger color."
    safe      "The safe action that completes a task, such as Save."
    safe-fg   "Text on the safe color."
    track     "The empty part of a slider, a bar, or a scroll area."
    bar       "The title bar of a window that ztk draws, as the windows of the site."
    bar-line  "The line under the title bar and the edge of the window."
    bar-fg    "The buttons of the title bar."
    thumb     "The thumb of a scrollbar."
    off-fg    "Text of a control that is off (disabled)."
}
set spec::checks {
    {fg bg 4.5} {fg surface 4.5} {muted surface 4.5} {accent-fg accent 4.5}
    {accent surface 3} {line surface 3} {focus surface 3} {warn-fg warn 4.5}
    {danger surface 4.5} {danger-fg danger 4.5} {fg rule 4.5}
    {safe-fg safe 4.5} {safe surface 3} {fg control 4.5}
    {fg bar 4.5} {bar-fg bar 3} {off-fg off-bg 4.5} {off-fg surface 4.5}
}

# The few sizes. Each space, radius, and line in the UI is one of these.
set spec::space  {1 4 2 8 3 12 4 16 5 24}
set spec::radius {s 2 m 3 l 7 flare 3 full 999}
# Where each radius goes. The guide prints this; theme.tcl uses the same steps.
# The widget commands of ztk that each page of the guide covers. check.tcl
# fails when ztk has a widget command that no page covers. ztk::pdfview
# is a canvas with two scrollbars and no rules of its own: the page of the
# canvas covers it.
set spec::covers {
    button {button ttk::button} entry {entry ttk::entry} spinbox {spinbox ttk::spinbox}
    combobox ttk::combobox check {checkbutton ttk::checkbutton} radio {radiobutton ttk::radiobutton}
    scale {scale ttk::scale} progress ttk::progressbar notebook ttk::notebook tree ttk::treeview
    listbox listbox text text scrollbar {scrollbar ttk::scrollbar} panel {frame ttk::frame}
    label {label ttk::label} labelframe {labelframe ttk::labelframe} menubutton {menubutton ttk::menubutton}
    menu menu message message paned {panedwindow ttk::panedwindow} separator ttk::separator
    sizegrip ttk::sizegrip canvas {canvas ztk::pdfview} window toplevel
    badge ztk::badge terminal ztk::terminal chart ztk::chart switch ttk::toggleswitch
}
set spec::radiusUse {s "check boxes, list rows" m "controls, panels, tabs" l "the outer edge of the ring of a panel" flare "the concave foot of a folder tab, where its line turns into the line of the page" full "badges, radio buttons, switches"}
# The smallest target of a finger, in CSS pixels: the height of each
# control and each row of a list on a touch screen (the Human Interface
# Guidelines of Apple; docs/dev/mobile-widgets.md).
set spec::touch 44
set spec::lines  {line 1 ring 2 ring-panel 4 focus 2}
set spec::type   {caption {12 400} body {13 400} heading {13 700} title {15 700}}
set spec::shades {
    rest  {inset 0 -1px 4px "Controls at rest puff out: the shade sits at the inside bottom edge."}
    press {inset 0 1px 4px "Pressed controls go in: the shade moves to the inside top edge."}
    field {inset 0 1px 4px "Fields are always in: you type into them."}
}
set spec::motion {
    color   {120ms "Colors of hover and focus fade in 120 ms."}
    press   {0ms   "Pressed shows at once: the hand must feel the click."}
    reduced {0ms   "With reduced motion, nothing fades."}
}

# The widgets. Each has:
#   name, cmd: the title and the command
#   make: a script that makes the widget as $w in the frame $f
#   states: the states the guide shows, each {name script}
#   rules: {state part selector props}: the theme rules; the table of
#          colors of each state comes from them
#   parts: callouts of the anatomy picture {label token fx fy side}
#   measure: dimension marks {padx N pady N}
#   behavior: the lines of behavior
set spec::widgets {}
proc spec::widget {id args} { lappend ::spec::widgets $id; set ::spec::w($id) $args }

set ctl {padding {4px 12px} border-radius 3px}

spec::widget button name Button cmd ttk::button \
    make {ttk::button $w -text "Cancel" -width 8} \
    states {rest {} hover {$w state hover} focus {focus $w} pressed {$w state pressed} disabled {$w state disabled}} \
    rules {
        rest  {} Button {background-color control color fg border-color line outline-color transparent box-shadow {rest shade}}
        hover {} Button:hover {border-color accent}
        focus {} Button:focus-visible {outline-color focus}
        pressed {} Button:active {background-color control color fg border-color line box-shadow {press shade-press}}
        disabled {} Button:disabled {background-color off-bg color off-fg border-color off-line box-shadow none}
    } \
    parts {{"label" type.body {text l} l} {"1 px line" line.line {line l} l} {"shade" shade.rest {shade b 0.62} b} {"radius" radius.m {corner tr 3} r}} \
    measure {padx 12 pady 4} \
    behavior {
        "Click or Space runs the command. Return runs the default button of the view."
        "Hover: the line turns accent. At rest a button has its 1 px line and no ring; the keyboard focus gives it an accent ring of 2 px, and a click gives none."
        "Press: the shade moves to the top edge; the fill stays."
        "Disabled: no shade, no ring color, text off-fg; it takes no focus."
    }

spec::widget primary name "Primary button" cmd {ttk::button -default active} \
    make {ttk::button $w -text "Save" -default active -width 8} \
    states {rest {} hover {$w state hover} focus {focus $w} pressed {$w state pressed} disabled {$w state disabled}} \
    rules {
        rest  {} {Button.primary, Button:default} {background-color safe color safe-fg border-color line box-shadow {rest shade-safe}}
        hover {} {Button.primary:hover, Button:default:hover} {background-color safe border-color line}
        focus {} {Button.primary:focus-visible, Button:default:focus-visible} {outline-color focus}
        pressed {} {Button.primary:active, Button:default:active} {background-color safe color safe-fg border-color line box-shadow {press shade-safe-press}}
        disabled {} {Button.primary:disabled, Button:default:disabled} {background-color off-bg color off-fg border-color off-line box-shadow none}
    } \
    parts {{"safe fill" color.safe {gap l} l} {"safe-fg text" color.safe-fg {text r} r} {"shade" shade.rest {shade b 0.62} b}} \
    measure {padx 12 pady 4} \
    behavior {
        "One per view: the safe action that completes the task, in green. Return runs it."
        "Hover keeps the fill; the press moves the shade to the top edge."
    }

spec::widget danger name "Danger button" cmd {ttk::button, class danger} \
    make {ttk::button $w -text "Delete" -width 8; ztk::class $w add danger} \
    states {rest {} hover {$w state hover} focus {focus $w} pressed {$w state pressed} disabled {$w state disabled}} \
    rules {
        rest  {} Button.danger {background-color danger color danger-fg border-color line box-shadow {rest shade-danger}}
        hover {} Button.danger:hover {background-color danger border-color line}
        focus {} Button.danger:focus-visible {outline-color focus}
        pressed {} Button.danger:active {background-color danger color danger-fg border-color line box-shadow {press shade-danger-press}}
        disabled {} Button.danger:disabled {background-color off-bg color off-fg border-color off-line box-shadow none}
    } \
    parts {{"danger fill" color.danger {gap l} l} {"danger-fg text" color.danger-fg {text r} r} {"shade" shade.rest {shade b 0.62} b}} \
    measure {padx 12 pady 4} \
    behavior {
        "An action that deletes or cannot be undone, in red. It is never the default: Return does not run it."
        "Hover keeps the fill; the press moves the shade to the top edge."
    }

spec::widget entry name Entry cmd ttk::entry \
    make {ttk::entry $w -width 22; $w insert 0 "ada@example.com"} \
    states {rest {} hover {$w state hover} focus {focus $w; $w icursor end} invalid {$w state invalid} disabled {$w state disabled}} \
    rules {
        rest  {} {Entry, Spinbox} {background-color field color fg border-color line box-shadow {field shade-field}}
        hover {} {Entry:hover, Spinbox:hover} {border-color accent}
        focus {} {Entry:focus, Spinbox:focus} {border-color focus outline-color focus}
        invalid {} {Entry:invalid, Spinbox:invalid} {border-color danger outline-color danger}
        disabled {} {Entry:disabled, Spinbox:disabled} {background-color off-bg color off-fg border-color off-line box-shadow none}
    } \
    parts {{"field fill" color.field {gap r} r} {"shade, always in" shade.field {shade t 0.3} t}} \
    measure {padx 12 pady 4} \
    behavior {
        "Click puts the caret; drag selects. Tab moves focus and selects all."
        "Focus: the line turns accent, with 1 px more inside it. The field keeps its size. The shade stays in at all times."
        "Invalid: the line and ring turn danger; the hint under the field says why."
    }

spec::widget spinbox name Spinbox cmd ttk::spinbox \
    make {ttk::spinbox $w -from 0 -to 99 -width 6; $w set 12} \
    states {rest {} hover {$w state hover} focus {focus $w} disabled {$w state disabled}} \
    rules {
        rest {} Spinbox {background-color field color fg border-color line}
    } \
    parts {{"arrows" color.muted {text r} r}} \
    measure {padx 12 pady 4} \
    behavior {"Up and Down step the value; the wheel steps it when the field has focus." "It follows the rules of Entry."}

spec::widget combobox name Combobox cmd ttk::combobox \
    make {ttk::combobox $w -values {Light Dark System} -width 12; $w set System} \
    states {rest {} hover {$w state hover} focus {focus $w} invalid {$w state invalid} disabled {$w state disabled}} \
    rules {
        rest {} TCombobox {background-color field color fg border-color line box-shadow {field shade-field}}
        rest {arrow} TCombobox::arrow {color muted background-color transparent}
        hover {arrow} {TCombobox:hover::arrow} {color fg background-color track}
        focus {} TCombobox:focus {border-color focus outline-color focus}
        invalid {} TCombobox:invalid {border-color danger outline-color danger}
        disabled {} TCombobox:disabled {background-color off-bg color off-fg border-color off-line box-shadow none}
    } \
    parts {{"arrow" color.muted {text r} r}} \
    measure {padx 12 pady 4} \
    behavior {"Click or Alt+Down opens the list. Up and Down move in it; Return picks." "Typing in an editable combobox filters nothing: it is a field."}

spec::widget check name Checkbutton cmd ttk::checkbutton \
    make {ttk::checkbutton $w -text "Send me updates" -variable ::cv; set ::cv 0} \
    states {off {} on {set ::cv 1} hover {$w state hover} focus {focus $w} disabled {$w state disabled}} \
    rules {
        off {indicator} Checkbutton::indicator {background-color field border-color line border-radius 2px}
        on  {indicator} {Checkbutton:checked::indicator, Checkbutton:indeterminate::indicator} {background-color accent border-color line}
        hover {indicator} Checkbutton:hover::indicator {border-color accent}
        disabled {indicator} Checkbutton:disabled::indicator {background-color off-bg color off-fg border-color off-line opacity 1}
    } \
    parts {{"box" radius.s {text l} l} {"label" type.body {text r} r}} \
    measure {} \
    behavior {"Click on the box or the label, or Space, turns it on or off." "On: accent fill, accent-fg check. Focus: a 2 px accent ring around the box."}

spec::widget radio name Radiobutton cmd ttk::radiobutton \
    make {ttk::radiobutton $w -text "System" -value s -variable ::rv; set ::rv x} \
    states {off {} on {set ::rv s} hover {$w state hover} focus {focus $w} disabled {$w state disabled}} \
    rules {
        off {indicator} Radiobutton::indicator {background-color field border-color line}
        on  {indicator} Radiobutton:checked::indicator {background-color accent border-color line}
        disabled {indicator} Radiobutton:disabled::indicator {background-color off-bg color off-fg border-color off-line opacity 1}
    } \
    parts {{"circle" radius.full {text l} l}} \
    measure {} \
    behavior {"Click or Space picks it. Up and Down move the choice in the group." "One group is one row or one column, with space 3 (12 px) between items."}

spec::widget switch name Switch cmd {ttk::checkbutton, class switch} \
    make {ttk::checkbutton $w -text "Show tips" -variable ::sv; ztk::class $w add switch; set ::sv 0} \
    states {off {} on {set ::sv 1} focus {focus $w} disabled {$w state disabled}} \
    rules {
        off {indicator} Checkbutton.switch::indicator {background-color line color surface}
        on {indicator} Checkbutton.switch:checked::indicator {background-color accent color surface}
        disabled {indicator} Checkbutton.switch:disabled::indicator {background-color off-line color off-bg}
    } \
    parts {{"track" radius.full {text l} l}} \
    measure {} \
    behavior {"A switch acts at once: no Save button after it." "Click, Space, or a drag of the knob turns it on or off." "`ttk::toggleswitch` has the same look: the rules of `Checkbutton.switch` apply to it."}

spec::widget segmented name "Segmented control" cmd {ttk::radiobutton, class segmented} \
    make {
        ttk::frame $w
        foreach {k t} {l Light d Dark s System} { ttk::radiobutton $w.$k -text $t -value $k -variable ::gv
        ztk::class $w.$k add segmented
        pack $w.$k -side left }
        set ::gv s
    } \
    target {$w.l} \
    states {rest {} hover {$w.l state hover} focus {focus $w.s} disabled {foreach c [winfo children $w] { $c state disabled }}} \
    rules {
        rest {} {Radiobutton.segmented, Frame Radiobutton.segmented} {background-color surface color fg border-color line box-shadow {rest shade}}
        hover {} Radiobutton.segmented:hover {background-color bg}
        rest {selected} Radiobutton.segmented:checked {background-color accent color accent-fg border-color line box-shadow {press shade-accent-press}}
        disabled {} Radiobutton.segmented:disabled {background-color off-bg color off-fg border-color off-line box-shadow none}
    } \
    parts {{"selected segment" color.accent {text r} r}} \
    measure {} \
    behavior {"A segmented control picks one view of the same data." "Left and Right move the choice."}

spec::widget scale name Scale cmd ttk::scale \
    make {ttk::scale $w -from 0 -to 100 -length 200; $w set 60} \
    states {rest {} hover {$w state hover} pressed {$w state pressed} focus {focus $w} disabled {$w state disabled}} \
    rules {
        rest {track} Scale::trough {background-color track}
        rest {fill} Scale::fill {background-color accent}
        rest {knob} Scale::slider {background-color surface border-color line box-shadow {rest shade}}
        hover {knob} Scale:hover::slider {border-color accent}
        pressed {knob} Scale:active::slider {border-color accent box-shadow {press shade-press}}
        focus {} Scale:focus-visible {outline-color focus}
    } \
    parts {{"fill" color.accent 0.3 0.5 t} {"knob" color.surface 0.6 0.5 b}} \
    measure {} \
    behavior {"Drag the knob, or click the track to jump. Left and Right step; Page keys step by 10."}

spec::widget progress name Progressbar cmd ttk::progressbar \
    make {ttk::progressbar $w -length 200 -value 40} \
    states {rest {} full {$w configure -value 100} busy {$w configure -mode indeterminate}} \
    rules {
        rest {track} TProgressbar::trough {background-color track}
        rest {bar} TProgressbar::bar {background-color accent}
    } \
    parts {{"bar" color.accent 0.2 0.5 t} {"track" color.rule 0.8 0.5 b}} \
    measure {} \
    behavior {"Shows work that takes more than 1 s. Indeterminate when the end is not known."}

spec::widget notebook name Notebook cmd ttk::notebook \
    make {ttk::notebook $w -width 200 -height 40; foreach t {General Account Privacy} { $w add [ttk::frame $w.[string tolower $t]] -text $t }} \
    states {rest {} second {$w select 1} focus {focus $w}} \
    rules {
        rest {tab} TNotebook::tab {color muted}
        rest {selected tab} TNotebook::tab-selected {background-color surface color fg border-color line}
        hover {tab} TNotebook::tab-hover {color fg}
        rest {page} TNotebook::client {background-color surface border-color line}
    } \
    parts {{"selected tab" color.surface 0.03 0.12 l}} \
    measure {} \
    behavior {"Click a tab, or Ctrl+Tab, to change the page. Left and Right move between tabs with focus."}

spec::widget tree name Treeview cmd ttk::treeview \
    make {
        ttk::treeview $w -columns size -height 3
        $w heading #0 -text Name
        $w heading size -text Size
        $w column #0 -width 140
        $w column size -width 60
        set p [$w insert {} end -text Projects -open 1]
        foreach n {ztcl ztk} { $w insert $p end -text $n -values 12M }
    } \
    states {rest {} selected {$w selection set [lindex [$w children [lindex [$w children {}] 0]] 0]} focus {focus $w; $w selection set [lindex [$w children [lindex [$w children {}] 0]] 0]}} \
    rules {
        rest {} Treeview {background-color field color fg border-color line}
        rest {heading} Treeview::heading {color muted}
        rest {rule} Treeview::separator {background-color rule}
        selected {row} Treeview::selection {background-color accent color accent-fg}
        hover {row} Treeview::hover {background-color track}
        focus {} Treeview:focus {border-color focus}
        focus {} Treeview:focus-visible {outline-color focus}
    } \
    parts {{"heading" type.heading 0.03 0.1 l} {"selection" color.accent 0.5 0.45 r}} \
    measure {} \
    behavior {"Click selects; Shift and Ctrl extend. Left and Right close and open. Return opens the item."}

spec::widget listbox name Listbox cmd listbox \
    make {listbox $w -height 4 -width 18; $w insert end Inbox Drafts Sent Archive} \
    states {rest {} selected {$w selection set 1} focus {focus $w; $w selection set 1}} \
    rules {
        rest {} Listbox {background-color field color fg border-color line}
        selected {row} Listbox::selection {background-color accent color accent-fg}
        focus {} Listbox:focus {border-color focus}
        focus {} Listbox:focus-visible {outline-color focus}
        disabled {} Listbox:disabled {color off-fg}
    } \
    parts {} measure {} \
    behavior {"Click selects. Up and Down move. Type a letter to jump to the first item with it."}

spec::widget text name Text cmd text \
    make {text $w -width 28 -height 3; $w insert end "Notes for the next release.\nOne line per change."} \
    states {rest {} focus {focus $w} disabled {$w configure -state disabled}} \
    rules {
        rest {} Text {background-color field color fg border-color line caret-color fg}
        rest {selection} Text::selection {background-color accent color accent-fg}
        focus {} Text:focus {border-color focus outline-color focus}
        disabled {} Text:disabled {color off-fg background-color off-bg}
    } \
    parts {} measure {} \
    behavior {"A field for many lines. Tab types a tab; Ctrl+Tab moves focus."}

spec::widget scrollbar name Scrollbar cmd ttk::scrollbar \
    make {
        ttk::scrollbar $w -orient vertical
        $w set 0.2 0.5
        $w configure -command {}
        place $w -width 14 -height 120
        ttk::frame [set ::pad $f.pad] -width 30 -height 120
        pack $::pad
    } \
    states {rest {} hover {$w state hover} pressed {$w state pressed}} \
    rules {
        rest {thumb} Scrollbar::thumb {background-color thumb}
        hover {track} Scrollbar:hover::trough {background-color track}
        pressed {thumb} Scrollbar:active::thumb {background-color thumb-press}
    } \
    parts {{"thumb" color.muted 0.5 0.35 r}} \
    measure {} \
    behavior {"The thumb is thin at rest and wider under the pointer."}

spec::widget badge name Badge cmd ztk::badge \
    make {ztk::badge $w -text "Restart to apply"} \
    states {
        neutral {}
        accent {$w configure -tone accent}
        warning {$w configure -tone warning}
        danger {$w configure -tone danger}
    } \
    rules {
        neutral {} Badge {background-color rule color fg box-shadow none}
        accent {} Badge.accent {background-color accent color accent-fg box-shadow none}
        warning {} Badge.warning {background-color warn color warn-fg box-shadow none}
        danger {} Badge.danger {background-color danger color danger-fg box-shadow none}
    } \
    parts {{"pill" radius.full {line l} l} {"warn fill" color.warn {gap r} r}} \
    measure {padx 12 pady 4} \
    behavior {"A badge states a fact the user must see; it has no action. Keep it to 3 words." "It is flat: no line and no shade, so it does not look like a button." "-tone names the colors: neutral, accent, warning, or danger."}

spec::widget terminal name Terminal cmd ztk::terminal \
    make {
        ztk::terminal $w -width 34 -height 4
        $w write "$ ztk run app.tcl\r\nready on port 8080\r\n$ "
    } \
    states {rest {} focus {focus $w}} \
    rules {
        rest {} Terminal {background-color field color fg border-color line}
        rest {selection} Terminal::selection {background-color accent color accent-fg}
        focus {} Terminal:focus {border-color focus outline-color focus}
    } \
    parts {} measure {} \
    behavior {"A screen of cells for a shell or a program. Keys go to the program; Ctrl+Shift+C copies."}

spec::widget panel name "Panel and tab" cmd {frame, class panel} \
    make {frame $w -padx 16 -pady 12; ztk::class $w add panel; label $w.l -text "Panel content"; pack $w.l} \
    states {rest {}} \
    rules {
        rest {} {Frame.panel, Frame Frame.panel} {background-color surface border-color line box-shadow {ring ring}}
    } \
    parts {{"4 px ring" line.ring-panel {ring t 0.3 4} t} {"radius" radius.m {corner tr 3} r}} \
    measure {} \
    behavior {"A panel groups one task. Its tab names the task and sits on its top line."}

spec::widget label name Label cmd {label, ttk::label} \
    make {ttk::label $w -text "Field label"} \
    states {rest {} disabled {$w state disabled}} \
    rules {
        rest {} {Label, TLabel} {color fg}
        disabled {} {Label:disabled, TLabel:disabled} {color off-fg}
    } \
    parts {} \
    behavior {"A label names a field or states a fact. It takes no focus and has no action."}

spec::widget labelframe name "Label frame" cmd {labelframe, ttk::labelframe} \
    make {ttk::labelframe $w -text "Account"; ttk::label $w.l -text "A group of fields"; pack $w.l -anchor w} \
    states {rest {}} \
    rules {
        rest {} {Labelframe, TLabelframe} {border-color line}
        rest {label} {Labelframe::label, TLabelframe::label} {color muted}
    } \
    parts {} \
    behavior {"A label frame groups fields inside a panel. Its label names the group; it takes no focus."}

spec::widget menubutton name Menubutton cmd {menubutton, ttk::menubutton} \
    make {ttk::menubutton $w -text "Sort by" -width 10} \
    states {rest {} hover {$w state hover} focus {focus $w} pressed {$w state pressed} disabled {$w state disabled}} \
    rules {
        rest {} {Menubutton, TMenubutton} {background-color surface color fg border-color line outline-color transparent box-shadow {rest shade}}
        hover {} {Menubutton:hover, TMenubutton:hover} {border-color accent}
        focus {} {Menubutton:focus-visible, TMenubutton:focus-visible} {outline-color focus}
        pressed {} {Menubutton:active, TMenubutton:active} {background-color surface color fg border-color line box-shadow {press shade-press}}
        disabled {} {Menubutton:disabled, TMenubutton:disabled} {background-color off-bg color off-fg border-color off-line box-shadow none}
        rest {arrow} {Menubutton::indicator, TMenubutton::indicator} {color muted}
    } \
    parts {} \
    behavior {
        "Click, Space, or Down opens its menu. It looks like a button with an arrow at the right."
        "Hover, focus, press, and disabled are the states of a button."
    }

spec::widget menu name Menu cmd menu \
    make {
        frame $w -width 1 -height 1
        menu $w.m -tearoff 0
        $w.m add command -label Open -accelerator Ctrl+O
        $w.m add command -label Save -accelerator Ctrl+S
        $w.m add separator
        $w.m add checkbutton -label "Show tips"
    } \
    target {$w.m} \
    post {$w.m} \
    states {rest {} active {$w.m activate 1}} \
    rules {
        rest {} Menu {background-color field color fg border-color line}
        active {active item} Menu::item-active {background-color accent color accent-fg}
        rest {separator} Menu::separator {background-color rule}
        rest {accelerator} Menu::accelerator {color muted}
    } \
    parts {} \
    behavior {
        "A menu opens from a menubutton, a menu bar, or a right click. Up and Down move; Return picks; Escape closes."
        "The active item has the accent fill. A ring, as a panel has, sets the menu off the window: no blur."
    }

spec::widget message name Message cmd message \
    make {message $w -width 220 -text "A message wraps its text to a width. Use it for a few lines of help."} \
    states {rest {}} \
    rules {
        rest {} Message {color fg}
    } \
    parts {} \
    behavior {"A message is text that wraps. It takes no focus and has no action."}

spec::widget paned name "Paned window" cmd {panedwindow, ttk::panedwindow} \
    make {ttk::panedwindow $w -orient horizontal -width 240 -height 60; $w add [ttk::label $w.a -text "Left"]; $w add [ttk::label $w.b -text "Right"]} \
    states {rest {}} \
    rules {
        rest {sash} {Panedwindow::sash, TPanedwindow::sash} {background-color line}
        drag {active sash} {Panedwindow::sash-active, TPanedwindow::sash-active} {background-color accent}
    } \
    parts {} \
    behavior {"Drag a sash to move it. The sash under the pointer turns into a wider accent bar."}

spec::widget separator name Separator cmd ttk::separator \
    make {ttk::separator $w -orient horizontal; pack $w -fill x; frame $f.len -width 240 -height 1; ztk::class $f.len add sheet; pack $f.len} \
    states {rest {}} \
    rules {
        rest {} TSeparator {background-color rule}
    } \
    parts {} \
    behavior {"A separator splits the groups of a panel. It is a rule, 1 px."}

spec::widget sizegrip name "Size grip" cmd ttk::sizegrip \
    make {ttk::sizegrip $w} \
    states {rest {}} \
    rules {
        rest {} TSizegrip {color muted}
    } \
    parts {} \
    behavior {"Drag the grip at the bottom right corner to change the size of the window."}

spec::widget canvas name Canvas cmd canvas \
    make {
        canvas $w -width 220 -height 80
        $w create line 12 60 60 24 108 48 156 16 204 40 -width 2 -fill [dict get $::spec::palette [ztk::style scheme] accent]
    } \
    states {rest {}} \
    rules {
        rest {} Canvas {background-color field border-color line}
    } \
    parts {} \
    behavior {"A canvas is a field for drawing. The app gives the color of each item; use the roles of the palette."}

spec::widget chart name Chart cmd ztk::chart \
    make {
        ztk::chart $w -width 240 -height 130 -categories {Mon Tue Wed Thu Fri} \
            -title "Tickets per day" -summary "Open tickets peak on Thursday."
        $w series add open -label Open -values {3 5 2 6 4}
        $w series add average -label Average -kind line -dash 1 -values {4 4 4 4 4}
    } \
    states {rest {}} \
    rules {} \
    parts {} \
    behavior {
        "A chart shows a few numbers next to each other. Bars compare the values of the categories; a line shows a trend, or a target over the bars."
        "The series take the colors of a fixed palette, in order, so a series keeps its color. Use -color only when a color has a meaning."
        "Give it a -title, and a -summary that says what the numbers show: a screen reader reads both."
        "It takes no focus and has no action."
    }

spec::widget window name Window cmd toplevel \
    make {ttk::label $w -text "The window behind the panels"} \
    target {.} \
    sheet window \
    states {rest {}} \
    rules {
        rest {} Toplevel {background-color bg}
    } \
    parts {} \
    behavior {"A window has the bg color. Panels sit on it, with a gap of space.4 to its edge."}

proc spec::token {path} {
    lassign [split $path .] kind name
    switch $kind {
        space  { return "[dict get $::spec::space $name] px" }
        radius { set v [dict get $::spec::radius $name]; return [expr {$v > 100 ? "full" : "$v px"}] }
        line   { return "[dict get $::spec::lines $name] px" }
        type   { lassign [dict get $::spec::type $name] s w; return "$s px / $w" }
        shade  { return "3 px" }
        color  { return "" }
    }
    return $path
}

# The CSS value of a prop of a rule: a color role becomes var(--role); a
# shade {kind role} becomes the shadow of the kind in the role color.
proc spec::cssValue {prop v} {
    if {$prop eq "box-shadow"} {
        if {$v eq "none"} { return none }
        lassign $v kind role
        if {$kind eq "ring"} { return "0 0 0 [dict get $::spec::lines ring-panel]px var(--$role)" }
        return "[lrange [dict get $::spec::shades $kind] 0 3] 0 var(--$role)"
    }
    if {[string match *color $prop] && [dict exists $::spec::palette light $v]} { return "var(--$v)" }
    return $v
}
