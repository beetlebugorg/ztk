//! The context menu of text in the macOS look (ztk#1075): a right click or
//! a Control-click on an entry, a spinbox, a combobox, or a text shows a
//! menu of the system with Look Up, Cut, Copy, Paste, and Select All, as a
//! text field of Cocoa does. With no selection, the click first selects the
//! word under the pointer, as Cocoa does, so Look Up and Copy act on it.
//! Look Up shows the popover of the dictionary at the start of the
//! baseline of the word (`ztk::mac::lookup`). The procedure is in the
//! namespace `::ztk::priv`, which has commands such as `menu` of its own,
//! so it names the commands of Tk with `::`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const App = @import("../app.zig").App;

const script =
    \\proc ::ztk::priv::textmenu {W x y X Y} {
    \\    ::focus $W
    \\    set top [winfo toplevel $W]
    \\    set istext [expr {[winfo class $W] eq "Text"}]
    \\    if {$istext} {
    \\        if {[$W tag ranges sel] eq ""} {
    \\            set a [$W index "@$x,$y wordstart"]
    \\            set b [$W index "$a wordend"]
    \\            if {[string trim [$W get $a $b]] ne ""} {$W tag add sel $a $b; $W mark set insert $b}
    \\        }
    \\        set sel [$W tag ranges sel]
    \\        set word [expr {$sel eq "" ? "" : [$W get {*}$sel]}]
    \\        set editable [expr {[$W cget -state] eq "normal"}]
    \\        set wx 0; set wy 0
    \\        if {$sel ne ""} {
    \\            lassign [$W dlineinfo [lindex $sel 0]] lx ly lw lh base
    \\            set wx [lindex [$W bbox [lindex $sel 0]] 0]
    \\            set wy [expr {$ly + $base}]
    \\        }
    \\    } else {
    \\        if {![$W selection present]} {
    \\            set s [$W get]
    \\            set i [$W index @$x]
    \\            set a [string wordstart $s $i]
    \\            set b [string wordend $s $i]
    \\            if {[string trim [string range $s $a [expr {$b - 1}]]] ne ""} {$W selection range $a $b; $W icursor $b}
    \\        }
    \\        set word ""
    \\        set wx 0; set wy 0
    \\        if {[$W selection present]} {
    \\            set f [$W index sel.first]
    \\            set word [string range [$W get] $f [expr {[$W index sel.last] - 1}]]
    \\            lassign [$W bbox $f] wx by bw bh
    \\            set font TkTextFont
    \\            catch {set font [$W cget -font]}
    \\            set wy [expr {$by + $bh - [::font metrics $font -descent]}]
    \\        }
    \\        set editable 0
    \\        catch {set editable [expr {[$W cget -state] eq "normal"}]}
    \\        if {[winfo class $W] in {TEntry TSpinbox TCombobox}} {
    \\            set editable [expr {![$W instate disabled] && ![$W instate readonly]}]
    \\        }
    \\    }
    \\    set m .__ztk_textmenu
    \\    ::destroy $m
    \\    ::menu $m -tearoff 0
    \\    set word [string trim $word]
    \\    if {$word ne ""} {
    \\        set label $word
    \\        if {[string length $label] > 30} {set label "[string range $label 0 28]…"}
    \\        set wx [expr {[winfo rootx $W] - [winfo rootx $top] + $wx}]
    \\        set wy [expr {[winfo rooty $W] - [winfo rooty $top] + $wy}]
    \\        $m add command -label "Look Up “$label”" -command [list ztk::mac::lookup $top $word $wx $wy]
    \\        $m add separator
    \\    }
    \\    set has [expr {$word ne ""}]
    \\    $m add command -label Cut -state [expr {$has && $editable ? "normal" : "disabled"}] -command [list event generate $W <<Cut>>]
    \\    $m add command -label Copy -state [expr {$has ? "normal" : "disabled"}] -command [list event generate $W <<Copy>>]
    \\    $m add command -label Paste -state [expr {$editable ? "normal" : "disabled"}] -command [list event generate $W <<Paste>>]
    \\    $m add separator
    \\    $m add command -label "Select All" -command [list event generate $W <<SelectAll>>]
    \\    ::tk_popup $m $X $Y
    \\    return $m
    \\}
    \\foreach c {Entry Spinbox TEntry TSpinbox TCombobox Text} {
    \\    bind $c <Button-3> {::ztk::priv::textmenu %W %x %y %X %Y}
    \\    bind $c <Control-Button-1> {::ztk::priv::textmenu %W %x %y %X %Y}
    \\}
;

/// The context menu of text in the Windows look (ztk#1080), as the edit
/// box of Windows has it: Undo, Cut, Copy, Paste, Delete, and Select All,
/// with their keys. A right click keeps the selection. Shift-F10 and the
/// Menu key show the menu at the insert cursor.
const win_script =
    \\proc ::ztk::priv::spellword {W x y} {
    \\    if {[winfo class $W] eq "Text"} {
    \\        set i [expr {$x eq "" ? [$W index insert] : [$W index @$x,$y]}]
    \\        lassign [split $i .] line ch
    \\        set r [::ztk::priv::spell word $W [$W get $line.0 "$line.0 lineend"] $ch]
    \\        if {$r eq ""} { return "" }
    \\        lassign $r a b
    \\        return [list $line.$a $line.$b [$W get $line.$a $line.$b]]
    \\    }
    \\    set i [expr {$x eq "" ? [$W index insert] : [$W index @$x]}]
    \\    set r [::ztk::priv::spell word $W [$W get] $i]
    \\    if {$r eq ""} { return "" }
    \\    lassign $r a b
    \\    return [list $a $b [string range [$W get] $a [expr {$b - 1}]]]
    \\}
    \\proc ::ztk::priv::spellreplace {W a b s} {
    \\    if {[winfo class $W] eq "Text"} {
    \\        $W replace $a $b $s
    \\        $W mark set insert "$a + [string length $s] chars"
    \\    } else {
    \\        ::ztk::priv::entry replace $W $a $b $s
    \\    }
    \\}
    \\proc ::ztk::priv::wintextmenu {W X Y {key 0}} {
    \\    ::focus $W
    \\    if {[winfo class $W] eq "Text"} {
    \\        set has [expr {[$W tag ranges sel] ne ""}]
    \\        set editable [expr {[$W cget -state] eq "normal"}]
    \\        set undo [expr {$editable && [$W edit canundo]}]
    \\    } else {
    \\        set has [$W selection present]
    \\        set editable 0
    \\        catch {set editable [expr {[$W cget -state] eq "normal"}]}
    \\        if {[winfo class $W] in {TEntry TSpinbox TCombobox}} {
    \\            set editable [expr {![$W instate disabled] && ![$W instate readonly]}]
    \\        }
    \\        set undo $editable
    \\    }
    \\    set paste [expr {$editable && ![catch {::clipboard get} clip] && $clip ne ""}]
    \\    set on {disabled normal}
    \\    set m .__ztk_textmenu
    \\    ::destroy $m
    \\    ::menu $m -tearoff 0
    \\    # A misspelled word at the pointer, or at the insert cursor for a
    \\    # key: its suggestions, then Add to dictionary and Ignore.
    \\    set sw ""
    \\    if {$editable} {
    \\        set x [expr {$key ? "" : $X - [winfo rootx $W]}]
    \\        set sw [::ztk::priv::spellword $W $x [expr {$Y - [winfo rooty $W]}]]
    \\    }
    \\    if {$sw ne ""} {
    \\        lassign $sw a b word
    \\        set sugg [::ztk::priv::spell suggest $W $word]
    \\        foreach s $sugg {
    \\            $m add command -label $s -command [list ::ztk::priv::spellreplace $W $a $b $s]
    \\        }
    \\        if {![llength $sugg]} { $m add command -label "No suggestions" -state disabled }
    \\        $m add command -label "Add to dictionary" -command [list ::ztk::priv::spell learn $W $word add]
    \\        $m add command -label Ignore -command [list ::ztk::priv::spell learn $W $word ignore]
    \\        $m add separator
    \\    }
    \\    $m add command -label Undo -accelerator Ctrl+Z -state [lindex $on $undo] -command [list event generate $W <<Undo>>]
    \\    $m add separator
    \\    $m add command -label Cut -accelerator Ctrl+X -state [lindex $on [expr {$has && $editable}]] -command [list event generate $W <<Cut>>]
    \\    $m add command -label Copy -accelerator Ctrl+C -state [lindex $on $has] -command [list event generate $W <<Copy>>]
    \\    $m add command -label Paste -accelerator Ctrl+V -state [lindex $on $paste] -command [list event generate $W <<Paste>>]
    \\    $m add command -label Delete -accelerator Del -state [lindex $on [expr {$has && $editable}]] -command [list event generate $W <<Clear>>]
    \\    $m add separator
    \\    $m add command -label "Select All" -accelerator Ctrl+A -command [list event generate $W <<SelectAll>>]
    \\    ::tk_popup $m $X $Y
    \\    return $m
    \\}
    \\proc ::ztk::priv::wintextmenukey {W} {
    \\    set b [$W bbox insert]
    \\    set X [winfo rootx $W]
    \\    set Y [winfo rooty $W]
    \\    if {$b ne ""} {
    \\        lassign $b x y w h
    \\        incr X $x
    \\        incr Y [expr {$y + $h}]
    \\    }
    \\    return [::ztk::priv::wintextmenu $W $X $Y 1]
    \\}
    \\foreach c {Entry Spinbox TEntry TSpinbox TCombobox Text} {
    \\    bind $c <Button-3> {::ztk::priv::wintextmenu %W %X %Y}
    \\    bind $c <Shift-Key-F10> {::ztk::priv::wintextmenukey %W}
    \\    bind $c <Key-Menu> {::ztk::priv::wintextmenukey %W}
    \\}
;

/// Adds the menu with the macOS or the Windows look. Run it after the
/// classes registered their bindings.
pub fn register(app: *App) !void {
    const look = app.platform.nativeLook() orelse "";
    if (std.mem.eql(u8, look, "macos")) _ = try app.it.eval(script);
    if (std.mem.eql(u8, look, "windows")) _ = try app.it.eval(win_script);
}
