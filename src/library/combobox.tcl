# The popdown of Tk for ttk::combobox: a toplevel `CB.popdown` of the class
# ComboboxPopdown with a frame `f`, a listbox `f.l`, and a scrollbar
# `f.sb`. A combobox uses it in the themes of Tk, or with the style option
# `-popdown window`; the other themes draw the list (src/ttk/combobox.zig).
# The procs and the bindings follow library/ttk/combobox.tcl of Tk 8.6.16
# (tag core-8-6-16), with the names that scripts and the tests of Tk call.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ttk::combobox {
    variable Values
}

# The grabs of a popdown. Tk keeps them in library/ttk/utils.tcl.
if {[info commands ::ttk::globalGrab] eq ""} {
    proc ::ttk::globalGrab {w} { catch {grab -global $w} }
    proc ::ttk::releaseGrab {w} { catch {grab release $w} }
}
if {[info commands ::ttk::traverseTo] eq ""} {
    proc ::ttk::traverseTo {w} {
        focus $w
        event generate $w <<TraverseIn>>
    }
}

bind ComboboxListbox <ButtonRelease-1> { ttk::combobox::LBSelected %W }
bind ComboboxListbox <Return>          { ttk::combobox::LBSelected %W }
bind ComboboxListbox <Escape>          { ttk::combobox::LBCancel %W }
bind ComboboxListbox <Tab>             { ttk::combobox::LBTab %W next }
bind ComboboxListbox <<PrevWindow>>    { ttk::combobox::LBTab %W prev }
bind ComboboxListbox <Destroy>         { ttk::combobox::LBCleanup %W }
bind ComboboxListbox <Motion>          { ttk::combobox::LBHover %W %x %y }
bind ComboboxListbox <Map>             { focus -force %W }
bind ComboboxPopdown <Map>             { ttk::combobox::MapPopdown %W }
bind ComboboxPopdown <Unmap>           { ttk::combobox::UnmapPopdown %W }
bind ComboboxPopdown <Button>          { ttk::combobox::Unpost [winfo parent %W] }


# Makes value `index` the current one, as a choice from the list does.
proc ttk::combobox::SelectEntry {cb index} {
    $cb current $index
    $cb selection range 0 end
    $cb icursor end
    event generate $cb <<ComboboxSelected>> -when mark
}

# The index of the current value, or -1 for none: Tk 9.1 gives the empty
# string for none.
proc ttk::combobox::Current {cb} {
    set i [$cb current]
    if {$i eq ""} {return -1}
    return $i
}

# The wheel over the field steps the current value, with no wrap.
proc ttk::combobox::Scroll {cb dir} {
    if {[$cb instate disabled]} return
    set max [llength [$cb cget -values]]
    set current [expr {[Current $cb] + $dir}]
    if {$max != 0 && $current == $current % $max} {
        SelectEntry $cb $current
    }
}

proc ttk::combobox::LBSelected {lb} {
    set cb [LBMaster $lb]
    LBSelect $lb
    Unpost $cb
    focus $cb
}

proc ttk::combobox::LBCancel {lb} {
    Unpost [LBMaster $lb]
}

# Tab in the list takes its choice and moves the focus on.
proc ttk::combobox::LBTab {lb dir} {
    set cb [LBMaster $lb]
    set next [expr {$dir eq "next" ? [tk_focusNext $cb] : [tk_focusPrev $cb]}]
    if {$next ne ""} {
        LBSelect $lb
        Unpost $cb
        after 0 [list ttk::traverseTo $next]
    }
}

proc ttk::combobox::LBHover {w x y} {
    $w selection clear 0 end
    $w activate @$x,$y
    $w selection set @$x,$y
}

proc ttk::combobox::MapPopdown {w} {
    [winfo parent $w] state pressed
    ttk::globalGrab $w
}

proc ttk::combobox::UnmapPopdown {w} {
    [winfo parent $w] state !pressed
    ttk::releaseGrab $w
}

# Makes the popdown of cb the first time and gives its path.
proc ttk::combobox::PopdownWindow {cb} {
    variable Options
    if {![info exists Options]} {
        # The options of the list, at the first popdown: an allocation
        # failure at the start of the program stays an error of memory.
        set Options 1
        option add *TCombobox*Listbox.font TkTextFont widgetDefault
        option add *TCombobox*Listbox.relief flat widgetDefault
        option add *TCombobox*Listbox.highlightThickness 0 widgetDefault
        option add *TCombobox*Listbox.background white widgetDefault
    }
    set top $cb.popdown
    if {![winfo exists $top]} {
        toplevel $top -class ComboboxPopdown -relief flat -borderwidth 0
        wm withdraw $top
        catch {wm attributes $top -type combo}
        wm overrideredirect $top true
        set f [ttk::frame $top.f -style ComboboxPopdownFrame]
        ttk::scrollbar $f.sb -orient vertical -command [list $f.l yview]
        listbox $f.l -listvariable ttk::combobox::Values($cb) \
            -yscrollcommand [list $f.sb set] -exportselection false \
            -selectmode browse -activestyle none
        bindtags $f.l [list $f.l ComboboxListbox Listbox $f all]
        grid $f.l -row 0 -column 0 -padx {1 0} -pady 1 -sticky nsew
        grid $f.sb -row 0 -column 1 -padx {0 1} -pady 1 -sticky ns
        grid columnconfigure $f 0 -weight 1
        grid rowconfigure $f 0 -weight 1
        grid $f -sticky news
        grid rowconfigure $top 0 -weight 1
        grid columnconfigure $top 0 -weight 1
    }
    return $top
}

# Fills the list, selects the current value, and shows the scrollbar only
# for more values than -height.
proc ttk::combobox::ConfigureListbox {cb} {
    variable Values
    set f [PopdownWindow $cb].f
    set values [$cb cget -values]
    set current [expr {max([Current $cb], 0)}]
    set Values($cb) $values
    $f.l selection clear 0 end
    $f.l selection set $current
    $f.l activate $current
    $f.l see $current
    set height [llength $values]
    if {$height > [$cb cget -height]} {
        set height [$cb cget -height]
        grid $f.sb
        grid configure $f.l -padx {1 0}
    } else {
        grid remove $f.sb
        grid configure $f.l -padx 1
    }
    $f.l configure -height $height
}

# Puts the popdown below cb, or above it when the screen has no room,
# moved by the -postoffset of the style.
proc ttk::combobox::PlacePopdown {cb popdown} {
    set x [winfo rootx $cb]
    set y [winfo rooty $cb]
    set w [winfo width $cb]
    set h [winfo height $cb]
    set style [$cb cget -style]
    if {$style eq ""} { set style TCombobox }
    foreach var {x y w h} delta [ttk::style lookup $style -postoffset {} {0 0 0 0}] {
        incr $var $delta
    }
    set H [winfo reqheight $popdown]
    set Y [expr {$y + $h + $H > [winfo screenheight $popdown] ? $y - $H : $y + $h}]
    wm geometry $popdown ${w}x${H}+${x}+${Y}
}

proc ttk::combobox::Post {cb} {
    if {[$cb instate disabled]} return
    uplevel #0 [$cb cget -postcommand]
    set popdown [PopdownWindow $cb]
    ConfigureListbox $cb
    update idletasks
    PlacePopdown $cb $popdown
    wm transient $popdown [winfo toplevel $cb]
    wm attributes $popdown -topmost 1
    wm deiconify $popdown
    raise $popdown
}

proc ttk::combobox::Unpost {cb} {
    if {[winfo exists $cb.popdown]} {
        wm withdraw $cb.popdown
    }
    grab release $cb.popdown
}

# The combobox of a listbox CB.popdown.f.l.
proc ttk::combobox::LBMaster {lb} {
    winfo parent [winfo parent [winfo parent $lb]]
}

proc ttk::combobox::LBSelect {lb} {
    set selection [$lb curselection]
    if {[llength $selection] == 1} {
        SelectEntry [LBMaster $lb] [lindex $selection 0]
    }
}

proc ttk::combobox::LBCleanup {lb} {
    variable Values
    unset -nocomplain Values([LBMaster $lb])
}
