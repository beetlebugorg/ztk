# Lamplighter 1: Streets as tabs

In this step a `ttk::notebook` becomes the map of a level: each tab is one street. You learn to put a canvas in each tab, to open and close tabs, to change the text of a tab, and to react when the player picks a tab.

## One canvas for each street

The game makes the notebook and three canvases at the start, one for each possible street ([the code](../../toys/lamplighter.tcl#L95-L99)). A canvas that is a child of the notebook can be a page of it:

```tcl
ttk::notebook .nb
pack .nb -fill both -expand 1 -padx 4 -pady 4
for {set i 0} {$i < 3} {incr i} {
    canvas .nb.s$i -width $W -height $H -highlightthickness 0 -background $dusk(sky0)
}
```

`start` empties the notebook with `forget` and adds one tab for each street of the level ([the code](../../toys/lamplighter.tcl#L295-L312)). Only the first tab is open: `-state disabled` shows a tab that the player cannot pick yet.

```tcl
foreach t [.nb tabs] { .nb forget $t }
for {set i 0} {$i < [llength $scenes]} {incr i} {
    .nb add .nb.s$i -text [lindex $scenes $i 0] -state [expr {$i ? "disabled" : "normal"}]
    street $i
}
```

The snippet has three streets of the level "Mill Steps". Click "Walk on" to open the next street, then click an open tab.

![A notebook with three tabs, Millrace ●, Mill ○, and Granary ○○, the tab Mill selected, and a button "Walk on" under it](../../site/shots/widget-ll-tabs-light.png)

<!-- widget: ll-tabs; title: Streets as tabs; shot: .walk invoke -->
```tcl
# Each street is a canvas in a tab. Click "Walk on" to open the next one.
ztk::style add {
    TNotebook { background-color: #15122a; }
    TNotebook::client { background-color: #15122a; border: 1px solid #3a3358; border-radius: 6px; }
    TNotebook::tab, TNotebook::tab-selected, TNotebook::tab-hover, TNotebook::tab-disabled { color: #8f86b0; padding: 4px 12px; }
    TNotebook::tab-selected, TNotebook::tab-hover { color: #f6ecd6; }
    TNotebook::tab-selected { background-color: #15122a; border-color: #3a3358; }
    TNotebook::tab-disabled { opacity: 0.4; }
    TNotebook::indicator { background-color: #ffd27a; }
}
. configure -background #15122a
ttk::notebook .nb
pack .nb -fill both -expand 1 -padx 4 -pady 4
set names {Millrace Mill Granary}
set lamps {1 1 2}
for {set i 0} {$i < 3} {incr i} {
    canvas .nb.s$i -width 340 -height 150 -highlightthickness 0 -background #24204a
    .nb.s$i create rectangle 0 120 340 150 -width 0 -fill #241b36
    .nb.s$i create text 170 60 -text [lindex $names $i] -fill #f6ecd6 -font {TkFixedFont 14 bold}
    # Each tab after the first is closed until you reach its street.
    .nb add .nb.s$i -text [lindex $names $i] -state [expr {$i ? "disabled" : "normal"}]
}
# The name of each tab gets a dot for each lamp: lit or not.
proc tabtext {lit} {
    for {set i 0} {$i < 3} {incr i} {
        set dots ""
        for {set k 0} {$k < [lindex $::lamps $i]} {incr k} { append dots [expr {$k < [lindex $lit $i] ? "●" : "○"}] }
        .nb tab $i -text "[lindex $::names $i] $dots"
    }
}
tabtext {1 0 0}
# A click on an open tab, or a new street, sends <<NotebookTabChanged>>.
bind .nb <<NotebookTabChanged>> { .walk configure -text "Walk on from [lindex $names [.nb index current]]" }
ttk::button .walk -text "Walk on" -command {
    set n [expr {[.nb index current] + 1}]
    if {$n < 3} { .nb tab $n -state normal; .nb select $n }
}
pack .walk -pady {0 6}
```

## The tab is a part of the game

The text of each tab has a dot for each lamp of its street: ● for a lit lamp, ○ for a dark one. The proc `tabtext` sets it with `.nb tab $i -text` each time a lamp lights ([the code](../../toys/lamplighter.tcl#L314-L324)). The player sees the lamps of the whole level without a map of its own.

When the hero walks off the right edge, the game opens the next tab and selects it ([the code](../../toys/lamplighter.tcl#L503-L514)):

```tcl
.nb tab $n -state normal
set h(spawnS) $n; set h(spawnX) 20; set h(spawnY) 150
enter $n 8; sfx select
```

## A click on a tab

A notebook sends `<<NotebookTabChanged>>` when the selected tab changes. The game binds it, so a click on a street that you saw moves the hero to the start of that street ([the code](../../toys/lamplighter.tcl#L333-L337)):

```tcl
bind .nb <<NotebookTabChanged>> {
    set n [.nb index current]
    if {$g(state) eq "play" && $n != $g(scene)} { enter $n 24; set h(y) 120; set h(vy) 0 }
}
```

The game also sends this event itself, when `enter` selects the tab of a new street. The test `$n != $g(scene)` tells the two apart: `enter` sets `g(scene)` first, so the test is false for its own event.

## Styles for the notebook

`ztk::style add` gives the tabs the colors of the night ([the code](../../toys/lamplighter.tcl#L85-L93)). A tab has a dim text, and the selected tab has a light text and a gold line under it. A closed tab has an opacity of 0.4. The game sets no option of the notebook for this.

![Lamplighter at the start of the level Mill Steps: three tabs, the card of the level, and the first street](../../site/shots/game-lamplighter-tabs.png)

**Next:** [2. Paint the night](sky.md).
