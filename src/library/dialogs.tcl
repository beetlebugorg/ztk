# The dialogs of Tk, drawn by ztk with its own widgets: tk_messageBox,
# tk_dialog, tk_chooseColor, tk_getOpenFile, tk_getSaveFile, and
# tk_chooseDirectory. src/dialogs.zig evaluates this
# file at the start. A backend with native dialogs registers its own
# commands first, and this file keeps them.
#
# Each dialog is a toplevel of the class Dialog with a grab. The script
# waits in vwait until a button sets the answer, then deletes the dialog
# and gives the answer. A backend with one window can set
# ::ztk::priv::dialogs_in_window. There a dialog is a frame of the class
# Dialog in the middle of its parent window, over a scrim, with the grab.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::ztk::dialog {
    variable answer ""
}

# Parses the options of a dialog: argv is a list of -option value pairs.
# Gives a dict of the options with their defaults. The message of a bad
# option lists the names of the defaults in their order.
proc ::ztk::dialog::Options {defaults argv} {
    set names [dict keys $defaults]
    set opts $defaults
    foreach {k v} $argv {
        if {![dict exists $defaults $k]} {
            set last [lindex $names end]
            set list [join [lrange $names 0 end-1] ", "]
            return -code error "bad option \"$k\": must be $list, or $last"
        }
    }
    if {[llength $argv] % 2} {
        return -code error "value for \"[lindex $argv end]\" missing"
    }
    foreach {k v} $argv { dict set opts $k $v }
    if {[dict exists $opts -parent] && ![winfo exists [dict get $opts -parent]]} {
        return -code error "bad window path name \"[dict get $opts -parent]\""
    }
    return $opts
}

# 1 when the dialogs are frames in the window of their parent.
proc ::ztk::dialog::InWindow {} {
    return [expr {[info exists ::ztk::priv::dialogs_in_window] && $::ztk::priv::dialogs_in_window}]
}

# 1 when a dialog is a toplevel on a layer of a page (the web build,
# ::ztk::priv::dialog_titles): it has no title bar, so the title goes at
# its top, and Tab and Shift-Tab stay among its widgets.
proc ::ztk::dialog::Layered {} {
    return [expr {[info exists ::ztk::priv::dialog_titles] && $::ztk::priv::dialog_titles}]
}

# Makes the toplevel of a dialog over its parent. In the window, it makes
# a scrim over the parent window of $w and the frame $w in its middle,
# with the title in the frame.
proc ::ztk::dialog::Toplevel {w parent title} {
    catch {destroy $w}
    if {[InWindow]} {
        set scrim ${w}__scrim
        catch {destroy $scrim}
        frame $scrim
        ::ztk::class $scrim add dialog-scrim
        place $scrim -x 0 -y 0 -relwidth 1 -relheight 1
        frame $w -class Dialog
        ::ztk::class $w add dialog-card
        place $w -relx 0.5 -rely 0.5 -anchor center
        raise $scrim
        raise $w
        bind $w <Destroy> [list ::ztk::dialog::DropScrim %W $w $scrim]
        if {$title ne ""} {
            label $w.__title -text $title -anchor w
            ::ztk::class $w.__title add dialog-title
            pack $w.__title -side top -fill x -padx 18 -pady {14 0}
        }
    } else {
        toplevel $w -class Dialog
        wm title $w $title
        catch {wm transient $w [winfo toplevel $parent]}
        wm protocol $w WM_DELETE_WINDOW [list $w.__cancel invoke]
        # A backend with no title bar (the web build) sets
        # ::ztk::priv::dialog_titles: the title goes at the top of the dialog.
        if {$title ne "" && [Layered]} {
            label $w.__title -text $title -anchor w
            ::ztk::class $w.__title add dialog-title
            pack $w.__title -side top -fill x -padx 18 -pady {14 0}
        }
    }
    button $w.__cancel -command [list set ::ztk::dialog::answer ""]
    return $w
}

# Deletes the scrim of a dialog in the window with the dialog.
proc ::ztk::dialog::DropScrim {path w scrim} {
    if {$path eq $w} { catch {destroy $scrim} }
}

# The dialogs in the window that wait, the last one on top.
namespace eval ::ztk::dialog { variable traps {} }

# Gives the keys of each widget of a dialog in the window to the
# bindings of the dialog: its tag goes before the tag of the toplevel.
# Tab and Shift-Tab move the focus among the widgets of the dialog only.
proc ::ztk::dialog::Trap {w} {
    variable traps
    lappend traps $w
    set todo [list $w]
    while {[llength $todo]} {
        set todo [lassign $todo c]
        if {$c ne $w} {
            set tags [bindtags $c]
            if {$w ni $tags} {
                set k [lsearch -exact $tags [winfo toplevel $c]]
                if {$k < 0} { set k end }
                bindtags $c [linsert $tags $k $w]
            }
        }
        lappend todo {*}[winfo children $c]
    }
    bind $w <Key-Tab> {::ztk::dialog::Cycle %W next; break}
    bind $w <Shift-Key-Tab> {::ztk::dialog::Cycle %W prev; break}
    bind $w <Key-ISO_Left_Tab> {::ztk::dialog::Cycle %W prev; break}
}

# Moves the focus from $from to the next or the previous widget of the
# dialog on top that accepts the focus.
proc ::ztk::dialog::Cycle {from dir} {
    variable traps
    set d [lindex $traps end]
    if {$d eq "" || ![winfo exists $d]} { return }
    set x $from
    for {set i 0} {$i < 10000} {incr i} {
        set x [expr {$dir eq "next" ? [tk_focusNext $x] : [tk_focusPrev $x]}]
        if {$x eq "" || $x eq $from} { return }
        if {$x eq $d || [string first $d. $x] == 0} {
            focus $x
            return
        }
    }
}

# Shows a dialog: the grab, the focus, and the wait for the answer.
# Gives the answer, and deletes the dialog. An error of the wait also
# releases the grab and deletes the dialog, and then goes to the caller.
# $multiple is 1 for an open with -multiple, whose answer is a list.
proc ::ztk::dialog::Wait {w focus {multiple 0}} {
    variable answer
    variable traps
    set answer "\0"
    set old [focus]
    set inside [InWindow]
    set trapped [expr {$inside || [Layered]}]
    set min ""
    if {$trapped} { Trap $w }
    if {$inside} {
        # The window grows to the size of the dialog with a margin, with
        # its minimum size, until the dialog goes away. A dialog that is
        # still taller than the window shows its bottom edge with the buttons.
        update idletasks
        set top [winfo toplevel $w]
        set needw [expr {[winfo reqwidth $w] + 32}]
        set needh [expr {[winfo reqheight $w] + 32}]
        if {$needw > [winfo width $top] || $needh > [winfo height $top]} {
            set min [list $top [wm minsize $top]]
            lassign [wm minsize $top] mw mh
            wm minsize $top [expr {max($needw, $mw)}] [expr {max($needh, $mh)}]
            update idletasks
        }
        # A dialog that is still wider than the window wraps its text in less width.
        set over [expr {[winfo reqwidth $w] + 16 - [winfo width $top]}]
        if {$over > 0} {
            set todo [list $w]
            while {[llength $todo]} {
                set todo [lassign $todo c]
                lappend todo {*}[winfo children $c]
                if {[catch {$c cget -wraplength} wl] || $wl <= 0} { continue }
                $c configure -wraplength [expr {max(120, $wl - $over)}]
            }
            update idletasks
        }
        if {[winfo reqheight $w] > [winfo height [winfo parent $w]]} {
            place configure $w -rely 1 -anchor s
        }
    }
    catch {grab $w}
    # A script that destroys the dialog ends the wait with no answer.
    # The + keeps the binding that drops the scrim of a dialog in a window,
    # and a dialog that comes back, as the one of Motif, gets it once.
    if {[string first ::ztk::dialog::Gone [bind $w <Destroy>]] < 0} {
        bind $w <Destroy> +[list ::ztk::dialog::Gone $w %W]
    }
    if {$focus ne "" && [winfo exists $focus]} { focus $focus }
    # The answer of `ztk::inject TOP dialog` (src/inject.zig) ends the
    # wait at once. With no value, the dialog gives the answer of its cancel.
    if {[info exists ::ztk::priv::dialog_answer]} {
        set v $::ztk::priv::dialog_answer
        unset ::ztk::priv::dialog_answer
        if {[llength $v] == 0} {
            catch {$w.__cancel invoke}
            if {$answer eq "\0"} { set answer "" }
        } else {
            set answer [expr {$multiple ? $v : [lindex $v 0]}]
        }
    }
    set code [catch {
        while {$answer eq "\0"} {
            vwait ::ztk::dialog::answer
            if {![winfo exists $w]} { break }
        }
    } msg opts]
    if {$answer eq "\0"} { set answer "" }
    set result $answer
    if {$trapped} { set traps [lrange $traps 0 end-1] }
    catch {grab release $w}
    catch {destroy $w}
    if {$min ne ""} { catch {wm minsize [lindex $min 0] {*}[lindex $min 1]} }
    if {$old ne "" && [winfo exists $old]} { catch {focus $old} }
    if {$code} { return -options $opts $msg }
    return $result
}

proc ::ztk::dialog::Gone {w W} {
    variable answer
    if {$W eq $w && $answer eq "\0"} { set answer "" }
}

# A text of a dialog in the locale of msgcat, from the messages of the
# namespace ::tk, as in the dialogs of Tk: an app translates "Cancel"
# with `namespace eval ::tk {msgcat::mcset de Cancel Abbrechen}`. With
# no msgcat (no capability clock), the text stays as it is.
proc ::ztk::dialog::Mc {text} {
    if {[llength [info commands ::msgcat::mc]] == 0} { return $text }
    return [namespace eval ::tk [list ::msgcat::mc $text]]
}

# The row of buttons $w.bot at the bottom right. Each item is {name
# label}. The label goes through Mc. The default button has the style
# class primary. Each button is $w.PREFIXNAME, as $w.bot.ok for the
# prefix `bot.`, or $w.ok and $w.button0, the names of the buttons of
# the message box and of tk_dialog in Tk, which the row holds with
# `pack -in`.
proc ::ztk::dialog::Buttons {w items default {prefix bot.}} {
    frame $w.bot
    ::ztk::class $w.bot add dialog-buttons
    set first ""
    foreach {name text} $items {
        set b $w.$prefix$name
        button $b -text [Mc $text] -command [list set ::ztk::dialog::answer $name]
        if {$name eq $default} { ::ztk::class $b add primary }
        if {$first eq ""} { set first $b }
    }
    foreach name [lreverse [dict keys $items]] {
        pack $w.$prefix$name -in $w.bot -side right -padx {6 0}
    }
    pack $w.bot -side bottom -fill x -padx 16 -pady {8 14}
    bind $w <Key-Return> {
        set f [focus]
        if {[winfo class $f] in {Button TButton}} { $f invoke }
    }
    return $first
}

# ---- tk_messageBox ----

proc ::ztk::dialog::tk_messageBox {args} {
    set opts [::ztk::dialog::MessageOptions $args]
    dict with opts {}
    # A backend with native message boxes shows its own.
    if {[info commands ::ztk::priv::nativemessagebox] ne ""} {
        set r [::ztk::priv::nativemessagebox ${-type} ${-icon} ${-title} ${-message} ${-detail} ${-default} ${-parent}]
    } else {
        set r [::ztk::dialog::MessageRun $opts]
    }
    # -command of Tk on macOS gets the button.
    if {[info exists -command] && ${-command} ne ""} { uplevel #0 [list {*}${-command} $r] }
    return $r
}

# Tk on X11 has its message box in Tcl as tk::MessageBox, which
# tk_messageBox calls, and Tk on Windows and macOS has none. ztk has it
# where it draws the message box itself.
if {[info commands ::ztk::priv::nativemessagebox] eq ""} {
    namespace eval ::tk {}
    proc ::tk::MessageBox {args} {
        return [::ztk::dialog::MessageRun [::ztk::dialog::MessageOptions $args]]
    }
}

# The options of a message box, checked, with -default filled in and
# `items`, the names and the labels of its buttons.
proc ::ztk::dialog::MessageOptions {argv} {
    set defaults {-default "" -detail "" -icon info -message "" -parent . -title "" -type ok}
    # Tk on macOS has -command too (ztk#1851).
    if {[tk windowingsystem] eq "aqua"} { lappend defaults -command "" }
    set opts [::ztk::dialog::Options $defaults $argv]
    dict with opts {}
    set types {
        abortretryignore {abort Abort retry Retry ignore Ignore}
        ok {ok OK}
        okcancel {ok OK cancel Cancel}
        retrycancel {retry Retry cancel Cancel}
        yesno {yes Yes no No}
        yesnocancel {yes Yes no No cancel Cancel}
    }
    if {![dict exists $types ${-type}]} {
        return -code error "bad -type value \"${-type}\": must be abortretryignore, ok, okcancel, retrycancel, yesno, or yesnocancel"
    }
    if {${-icon} ni {error info question warning}} {
        return -code error "bad -icon value \"${-icon}\": must be error, info, question, or warning"
    }
    set items [dict get $types ${-type}]
    if {${-default} ne ""} {
        if {![dict exists $items ${-default}]} {
            return -code error "bad -default value \"${-default}\": must be abort, retry, ignore, ok, cancel, no, or yes"
        }
    } else {
        set -default [lindex $items 0]
    }
    dict set opts -default ${-default}
    dict set opts items $items
    return $opts
}

# Shows the message box that ztk draws and gives the answer.
proc ::ztk::dialog::MessageRun {opts} {
    dict with opts {}
    set w [::ztk::dialog::MessageBox ${-parent} ${-title} ${-icon} ${-message} ${-detail} $items ${-default}]
    return [::ztk::dialog::Wait $w $w.${-default}]
}

# Builds the window of a message box and gives its path. The Escape key
# and the close button give the cancel answer of the type: cancel, or
# no, abort, or ok when the type has no cancel button.
proc ::ztk::dialog::MessageBox {parent title icon message detail items default} {
    set w [::ztk::dialog::Toplevel .__tk__messagebox $parent $title]
    set names [dict keys $items]
    foreach c {cancel no abort ok} {
        if {$c in $names} { $w.__cancel configure -command [list set ::ztk::dialog::answer $c]; break }
    }
    bind $w <Key-Escape> [list $w.__cancel invoke]
    ::ztk::dialog::Buttons $w $items $default ""
    frame $w.top
    set glyph [dict get {error ! info i question ? warning !} $icon]
    label $w.top.icon -text $glyph
    ::ztk::class $w.top.icon add dialog-icon $icon
    ttk::label $w.top.msg -text $message -justify left -anchor w -wraplength 320
    ::ztk::class $w.top.msg add dialog-message
    pack $w.top.icon -side left -anchor n -padx {0 14}
    pack $w.top.msg -side top -anchor w -fill x
    if {$detail ne ""} {
        ttk::label $w.top.dtl -text $detail -justify left -anchor w -wraplength 320
        ::ztk::class $w.top.dtl add dialog-detail
        pack $w.top.dtl -side top -anchor w -fill x -pady {6 0}
    }
    pack $w.top -side top -fill both -expand 1 -padx 18 -pady {18 4}
    return $w
}

# ---- tk_dialog ----

proc ::ztk::dialog::tk_dialog {w title text bitmap default args} {
    ::ztk::dialog::Toplevel $w . $title
    # The bitmap is $w.bitmap, as in Tk, which gives the error of an
    # unknown bitmap before the dialog shows.
    if {$bitmap ne "" && [catch {label $w.bitmap -bitmap $bitmap} msg]} {
        destroy $w
        return -code error $msg
    }
    $w.__cancel configure -command [list set ::ztk::dialog::answer -1]
    set items {}
    set i 0
    foreach s $args { lappend items $i $s; incr i }
    # The buttons are $w.button0, $w.button1, and so on, as in Tk.
    ::ztk::dialog::Buttons $w $items $default button
    frame $w.top
    if {$bitmap ne ""} {
        pack $w.bitmap -in $w.top -side left -anchor n -padx {0 14}
        raise $w.bitmap
    }
    # The message is $w.msg, as in Tk, so a script can configure it.
    ttk::label $w.msg -text $text -justify left -anchor w -wraplength 320
    ::ztk::class $w.msg add dialog-message
    pack $w.msg -in $w.top -side top -anchor w -fill x
    pack $w.top -side top -fill both -expand 1 -padx 18 -pady {18 4}
    # Return invokes the button with the focus, or else the default one.
    bind $w <Key-Return> [list ::ztk::dialog::DialogReturn $w $default]
    set focus ""
    if {[string is integer -strict $default] && $default >= 0 && [winfo exists $w.button$default]} {
        set focus $w.button$default
    }
    if {$focus eq ""} { set focus $w }
    # A dialog that a script destroys gives -1, as in Tk.
    set r [::ztk::dialog::Wait $w $focus]
    if {$r eq ""} { return -1 }
    return $r
}

proc ::ztk::dialog::DialogReturn {w default} {
    set f [focus]
    if {$f ne "" && [winfo class $f] in {Button TButton}} {
        $f invoke
    } elseif {[string is integer -strict $default] && [winfo exists $w.button$default]} {
        $w.button$default invoke
    }
}

# ---- tk_chooseColor ----

proc ::ztk::dialog::tk_chooseColor {args} {
    set opts [::ztk::dialog::Options [list -initialcolor "" -parent . -title [::ztk::dialog::Mc "Choose a color"]] $args]
    dict with opts {}
    # With no -initialcolor, the dialog starts with the last color that
    # it gave, as in Tk.
    set rgb {128 128 128}
    if {[info exists ::ztk::dialog::lastcolor]} { set rgb $::ztk::dialog::lastcolor }
    if {${-initialcolor} ne ""} {
        if {[catch {winfo rgb . ${-initialcolor}} c eo]} {
            # The message and the code of winfo rgb, as in Tk.
            return -code error -errorcode [dict get $eo -errorcode] $c
        }
        set rgb {}
        foreach v $c { lappend rgb [expr {$v / 257}] }
    }
    if {[info commands ::ztk::priv::nativecolor] ne ""} {
        return [::ztk::priv::nativecolor ${-title} {*}$rgb ${-parent}]
    }
    set w [::ztk::dialog::ColorBox ${-parent} ${-title} $rgb]
    set r [::ztk::dialog::Wait $w $w.bot.ok]
    if {$r ne ""} {
        set ::ztk::dialog::lastcolor [lmap v [winfo rgb . $r] { expr {$v / 257} }]
    }
    return $r
}

# Where the backend has no color dialog, the dialog that ztk draws is
# tk::dialog::color::, as on X11 in Tk, and the scripts and the tests of
# Tk find it there.
namespace eval ::tk::dialog::color {}
if {[info commands ::ztk::priv::nativecolor] eq ""} {
    proc ::tk::dialog::color:: {args} {
        return [tk_chooseColor {*}$args]
    }
}

# Sets the color from the fields of red, green, and blue: a number from 0
# to 255 in each. A field with other text keeps its color.
proc ::tk::dialog::color::HandleRGBEntry {w} {
    upvar #0 ::tk::dialog::color::[winfo name $w] data
    foreach n {r g b} name {red green blue} {
        set v [string trim [$data($name,entry) get]]
        if {[string is integer -strict $v]} {
            set ::ztk::dialog::color($n) [expr {max(0, min(255, $v))}]
        }
    }
    ::ztk::dialog::ColorScale $w
}

namespace eval ::ztk::dialog {
    variable swatches {
        #ef4444 #f97316 #f59e0b #eab308 #84cc16 #22c55e
        #10b981 #14b8a6 #06b6d4 #0ea5e9 #3b82f6 #6366f1
        #8b5cf6 #a855f7 #d946ef #ec4899 #f43f5e #78716c
        #000000 #404040 #808080 #c0c0c0 #e5e5e5 #ffffff
    }
}

proc ::ztk::dialog::ColorBox {parent title rgb} {
    variable swatches
    # The names of Tk: the dialog is __tk__color under its parent, and the
    # array ::tk::dialog::color::__tk__color has its buttons and fields.
    set w [::ztk::dialog::Toplevel [expr {$parent eq "." ? ".__tk__color" : "$parent.__tk__color"}] $parent $title]
    upvar #0 ::tk::dialog::color::__tk__color data
    bind $w <Key-Escape> [list $w.__cancel invoke]
    ::ztk::dialog::Buttons $w {cancel Cancel ok OK} ok
    $w.bot.ok configure -command [list ::ztk::dialog::ColorDone $w]
    $w.bot.cancel configure -command [list set ::ztk::dialog::answer ""]
    set data(okBtn) $w.bot.ok
    set data(cancelBtn) $w.bot.cancel
    frame $w.top
    frame $w.top.sw
    set i 0
    foreach c $swatches {
        frame $w.top.sw.c$i -width 22 -height 22 -background $c
        ::ztk::class $w.top.sw.c$i add dialog-swatch
        bind $w.top.sw.c$i <Button-1> [list ::ztk::dialog::ColorSet $w $c]
        grid $w.top.sw.c$i -row [expr {$i / 6}] -column [expr {$i % 6}] -padx 2 -pady 2
        incr i
    }
    frame $w.top.pv -width 64 -height 64
    ::ztk::class $w.top.pv add dialog-swatch
    frame $w.top.rgb
    foreach n {r g b} label {Red Green Blue} name {red green blue} v $rgb {
        set ::ztk::dialog::color($n) $v
        label $w.top.rgb.l$n -text $label
        ttk::scale $w.top.rgb.s$n -from 0 -to 255 -length 160 -variable ::ztk::dialog::color($n) \
            -command [list ::ztk::dialog::ColorScale $w]
        # The number of the channel, from 0 to 255; Return sets it.
        entry $w.top.rgb.e$n -width 4 -justify right
        bind $w.top.rgb.e$n <Key-Return> [list ::tk::dialog::color::HandleRGBEntry $w]
        bind $w.top.rgb.e$n <FocusOut> [list ::tk::dialog::color::HandleRGBEntry $w]
        set data($name,entry) $w.top.rgb.e$n
        grid $w.top.rgb.l$n $w.top.rgb.s$n $w.top.rgb.e$n -sticky w -padx 2 -pady 2
    }
    label $w.top.rgb.lhex -text Hex
    entry $w.top.rgb.hex -width 9 -textvariable ::ztk::dialog::color(hex)
    grid $w.top.rgb.lhex $w.top.rgb.hex -sticky w -padx 2 -pady 2
    bind $w.top.rgb.hex <Key-Return> [list ::ztk::dialog::ColorHex $w]
    grid $w.top.sw $w.top.pv -sticky nw -padx 6
    grid $w.top.rgb - -sticky w -padx 6 -pady {10 0}
    pack $w.top -side top -fill both -expand 1 -padx 16 -pady {16 4}
    ::ztk::dialog::ColorScale $w
    return $w
}

proc ::ztk::dialog::ColorHex {w} {
    variable color
    if {[catch {winfo rgb . $color(hex)} c]} { return }
    lassign $c r g b
    ColorSet $w [format #%02x%02x%02x [expr {$r / 257}] [expr {$g / 257}] [expr {$b / 257}]]
}

proc ::ztk::dialog::ColorSet {w c} {
    variable color
    scan $c #%2x%2x%2x color(r) color(g) color(b)
    ColorScale $w
}

proc ::ztk::dialog::ColorScale {w args} {
    variable color
    foreach n {r g b} { set color($n) [expr {int(round($color($n)))}] }
    set color(hex) [format #%02x%02x%02x $color(r) $color(g) $color(b)]
    if {[winfo exists $w.top.pv]} { $w.top.pv configure -background $color(hex) }
    foreach n {r g b} {
        set e $w.top.rgb.e$n
        if {[winfo exists $e] && [$e get] ne $color($n)} {
            $e delete 0 end
            $e insert 0 $color($n)
        }
    }
}

proc ::ztk::dialog::ColorDone {w} {
    variable color
    ColorHex $w
    set ::ztk::dialog::answer $color(hex)
}

# ---- tk fontchooser ----

# Where the backend has no font dialog or panel, `tk fontchooser show` shows the
# dialog that ztk draws, .__tk__fontdialog under -parent. The dialog does
# not wait: `show` returns, and OK, Apply, and Cancel end its work. Each
# change of the family, the style, the size, or an effect shows in the
# sample. OK and Apply set -font, call -command with the font, and send
# <<TkFontchooserFontChanged>> to -parent. The names of Tk, the commands
# ::tk::fontchooser::Configure, Show, and Hide, the buttons $w.ok,
# $w.cancel, and $w.apply, and the variable ::tk_dialog with the dialog,
# are the ones that the tests of Tk use.
namespace eval ::ztk::dialog {
    variable fontsizes {8 9 10 11 12 14 16 18 20 22 24 26 28 36 48 72}
    variable fontstyles {Regular Italic Bold {Bold Italic}}
}
if {[info commands ::ztk::priv::nativefont] eq "" && [info commands ::ztk::priv::fontpanel] eq ""} {
    namespace eval ::tk::fontchooser {}
    proc ::tk::fontchooser::Configure {args} {
        return [::ztk::priv::tk_fontchooser configure {*}$args]
    }
    proc ::tk::fontchooser::Show {} { return [::ztk::priv::tk_fontchooser show] }
    proc ::tk::fontchooser::Hide {} { return [::ztk::priv::tk_fontchooser hide] }
}

proc ::ztk::dialog::FontPath {parent} {
    return [expr {$parent eq "." ? ".__tk__fontdialog" : "$parent.__tk__fontdialog"}]
}

# Shows the dialog, or raises it when it shows.
proc ::ztk::dialog::FontShow {} {
    upvar #0 ::ztk::priv::fontchooser fc
    variable font
    variable fontsizes
    variable fontstyles
    set parent $fc(-parent)
    set w [FontPath $parent]
    if {[winfo exists $w]} {
        raise $w
        return
    }
    set title $fc(-title)
    if {$title eq ""} { set title [Mc Font] }
    # The first choice: -font, else the default font of the app.
    set f $fc(-font)
    if {$f eq "" || [catch {font actual $f} a]} { set a [font actual TkDefaultFont] }
    set size [dict get $a -size]
    # A size below 0 is in pixels.
    if {$size < 0} { set size [expr {round(-$size * 72.0 / [winfo fpixels . 1i])}] }
    set font(family) [dict get $a -family]
    set font(size) $size
    set font(lastsize) $size
    set bold [expr {[dict get $a -weight] eq "bold"}]
    set italic [expr {[dict get $a -slant] eq "italic"}]
    set font(style) [lindex $fontstyles [expr {2 * $bold + $italic}]]
    set font(styletext) [Mc $font(style)]
    set font(under) [dict get $a -underline]
    set font(over) [dict get $a -overstrike]

    set w [Toplevel $w $parent $title]
    $w.__cancel configure -command [list ::ztk::dialog::FontEnd $w 0]
    ::ztk::dialog::Buttons $w {apply Apply cancel Cancel ok OK} ok {}
    $w.ok configure -command [list ::ztk::dialog::FontEnd $w 1]
    $w.cancel configure -command [list ::ztk::dialog::FontEnd $w 0]
    $w.apply configure -command [list ::ztk::dialog::FontApply $w]
    if {$fc(-command) eq ""} { pack forget $w.apply }
    bind $w <Key-Escape> [list ::ztk::dialog::FontEnd $w 0]
    bind $w <Key-Return> [list ::ztk::dialog::FontReturn $w]

    frame $w.top
    set col 0
    foreach part {family style size} text {Font: {Font style:} Size:} width {26 14 6} {
        set c $w.top.$part
        frame $c
        label $c.l -text [Mc $text] -anchor w
        entry $c.e -width $width -textvariable ::ztk::dialog::font([expr {$part eq "style" ? "styletext" : $part}])
        listbox $c.lb -height 8 -width $width -exportselection 0 \
            -yscrollcommand [list $c.sb set]
        scrollbar $c.sb -command [list $c.lb yview]
        grid $c.l - -sticky w
        grid $c.e - -sticky we -pady {2 4}
        grid $c.lb $c.sb -sticky nswe
        grid columnconfigure $c 0 -weight 1
        grid rowconfigure $c 2 -weight 1
        grid $c -row 0 -column $col -sticky nswe -padx 4
        bind $c.lb <<ListboxSelect>> [list ::ztk::dialog::FontPick $w $part]
        bind $c.e <KeyRelease> [list ::ztk::dialog::FontTyped $w $part]
        incr col
    }
    grid columnconfigure $w.top 0 -weight 1
    grid rowconfigure $w.top 0 -weight 1
    $w.top.family.lb insert end {*}[lsort -dictionary -unique [font families]]
    foreach s $fontstyles { $w.top.style.lb insert end [Mc $s] }
    grid remove $w.top.style.sb
    $w.top.size.lb insert end {*}$fontsizes

    frame $w.fx
    checkbutton $w.fx.under -text [Mc Underline] -variable ::ztk::dialog::font(under) \
        -command [list ::ztk::dialog::FontSample $w]
    checkbutton $w.fx.over -text [Mc Overstrike] -variable ::ztk::dialog::font(over) \
        -command [list ::ztk::dialog::FontSample $w]
    pack $w.fx.under $w.fx.over -side left -padx {0 12}
    labelframe $w.sf -text [Mc Sample]
    label $w.sf.sample -text AaBbYyZz01 -height 2
    pack $w.sf.sample -fill both -expand 1 -padx 8 -pady 8

    pack $w.top -side top -fill both -expand 1 -padx 12 -pady {14 4}
    pack $w.fx -side top -fill x -padx 16 -pady 4
    pack $w.sf -side top -fill x -padx 16 -pady 4
    FontSync $w
    FontSample $w

    set fc(-visible) 1
    set ::tk_dialog $w
    # The tests of Tk 9.1 find the dialog here, as fontchooser.tcl of Tk
    # 9.1 sets it under tcltest.
    if {[package provide tcltest] ne {}} {
        set ::tk::test::dialog::testDialog $w
    }
    variable fontw $w
    if {[InWindow] || [Layered]} { Trap $w }
    bind $w <Destroy> +[list ::ztk::dialog::FontGone $w %W]
    catch {event generate $parent <<TkFontchooserVisibility>>}
    focus $w.top.family.e
    return
}

# `tk fontchooser hide`: closes the dialog that shows.
proc ::ztk::dialog::FontHide {} {
    variable fontw
    if {[info exists fontw] && [winfo exists $fontw]} { destroy $fontw }
}

# Return: a focused button gets its click, else OK.
proc ::ztk::dialog::FontReturn {w} {
    set f [focus]
    if {$f ne "" && [winfo class $f] in {Button TButton}} {
        $f invoke
    } else {
        $w.ok invoke
    }
}

# The font of the dialog now, as {family size ?bold? ?italic? ?underline?
# ?overstrike?}.
proc ::ztk::dialog::FontValue {} {
    variable font
    set v [list $font(family) $font(lastsize)]
    if {[string match Bold* $font(style)]} { lappend v bold }
    if {[string match *Italic $font(style)]} { lappend v italic }
    if {$font(under)} { lappend v underline }
    if {$font(over)} { lappend v overstrike }
    return $v
}

# Selects in each list the item of the value now.
proc ::ztk::dialog::FontSync {w} {
    variable font
    variable fontstyles
    foreach part {family style size} value [list $font(family) $font(style) $font(size)] {
        set lb $w.top.$part.lb
        $lb selection clear 0 end
        if {$part eq "style"} {
            set i [lsearch -exact $fontstyles $value]
        } else {
            set i [lsearch -exact -nocase [$lb get 0 end] $value]
        }
        if {$i >= 0} {
            $lb selection set $i
            $lb activate $i
            $lb see $i
        }
    }
}

proc ::ztk::dialog::FontSample {w} {
    if {[winfo exists $w.sf.sample]} { $w.sf.sample configure -font [FontValue] }
}

# A click in a list sets its value.
proc ::ztk::dialog::FontPick {w part} {
    variable font
    variable fontstyles
    set lb $w.top.$part.lb
    set i [lindex [$lb curselection] 0]
    if {$i eq ""} { return }
    switch -- $part {
        family { set font(family) [$lb get $i] }
        style {
            set font(style) [lindex $fontstyles $i]
            set font(styletext) [$lb get $i]
        }
        size {
            set font(size) [$lb get $i]
            set font(lastsize) $font(size)
        }
    }
    FontSample $w
}

# A key in a field: the first item of the list that starts with the text
# gets the selection, and a whole name or a size sets the value.
proc ::ztk::dialog::FontTyped {w part} {
    variable font
    variable fontstyles
    set lb $w.top.$part.lb
    set text [$w.top.$part.e get]
    set items [$lb get 0 end]
    set i -1
    if {$text ne ""} {
        set i [lsearch -glob -nocase $items "[string map {* \\* ? \\? [ \\[ \\ \\\\} $text]*"]
    }
    $lb selection clear 0 end
    if {$i >= 0} {
        $lb selection set $i
        $lb see $i
    }
    set exact [lsearch -exact -nocase $items $text]
    switch -- $part {
        family { if {$exact >= 0} { set font(family) [lindex $items $exact] } }
        style { if {$exact >= 0} { set font(style) [lindex $fontstyles $exact] } }
        size {
            set font(size) $text
            if {[string is integer -strict $text] && $text > 0 && $text <= 1000} {
                set font(lastsize) $text
            }
        }
    }
    FontSample $w
}

# Apply: the font goes in -font and to -command, and -parent gets
# <<TkFontchooserFontChanged>>.
proc ::ztk::dialog::FontApply {w} {
    upvar #0 ::ztk::priv::fontchooser fc
    set v [FontValue]
    set fc(-font) $v
    if {$fc(-command) ne ""} { uplevel #0 [linsert $fc(-command) end $v] }
    catch {event generate $fc(-parent) <<TkFontchooserFontChanged>>}
}

# OK applies the font and closes the dialog; Cancel closes it.
proc ::ztk::dialog::FontEnd {w ok} {
    if {$ok} { FontApply $w }
    catch {destroy $w}
}

# The dialog is gone: -visible goes to 0, and -parent gets
# <<TkFontchooserVisibility>>.
proc ::ztk::dialog::FontGone {w W} {
    variable traps
    if {$W ne $w} { return }
    upvar #0 ::ztk::priv::fontchooser fc
    set i [lsearch -exact $traps $w]
    if {$i >= 0} { set traps [lreplace $traps $i $i] }
    if {[info exists ::tk_dialog] && $::tk_dialog eq $w} { set ::tk_dialog {} }
    set fc(-visible) 0
    catch {event generate [winfo parent $w] <<TkFontchooserVisibility>>}
}

# ---- The file dialogs ----

# The filters of -filetypes: a list of {name patterns}, with the patterns
# as glob patterns. A pattern ".txt" is "*.txt".
proc ::ztk::dialog::Filters {types} {
    set out {}
    foreach t $types {
        if {[llength $t] < 2 || [llength $t] > 3} {
            return -code error "bad file type \"$t\", should be \"typeName {extension ?extensions ...?} ?{macType ?macTypes ...?}?\""
        }
        # A type of the Mac is four characters, as Tk checks on each platform.
        foreach m [lindex $t 2] {
            if {[string length $m] != 4} {
                return -code error "bad Macintosh file type \"$m\""
            }
        }
        set pats {}
        foreach p [lindex $t 1] {
            if {[string index $p 0] eq "."} { set p *$p }
            lappend pats $p
        }
        lappend out [lindex $t 0] $pats
    }
    return $out
}

# The folders and the files that the file dialog shows. With the variable
# ::ztk::dialog::fakefs, a dict of `home` (a path) and `items` (each path
# with {d MTIME} for a folder or {f SIZE MTIME} for a file), the dialog
# shows those items in place of the disk, so that a picture of the dialog
# is the same on each run (tools/samples.tcl). Else it asks the disk.
proc ::ztk::dialog::Fs {op args} {
    variable fakefs
    if {![info exists fakefs]} {
        switch -- $op {
            isdir { return [file isdirectory [lindex $args 0]] }
            exists { return [file exists [lindex $args 0]] }
            readable { return [file readable [lindex $args 0]] }
            home { return [file home] }
            volumes { return [file volumes] }
            pwd { return [pwd] }
            normalize { return [file normalize [lindex $args 0]] }
            size { return [file size [lindex $args 0]] }
            mtime { return [file mtime [lindex $args 0]] }
            glob {
                lassign $args dir type pat
                set t [expr {$type eq "" ? {} : [list -types $type]}]
                return [glob -nocomplain -tails {*}$t -directory $dir -- $pat]
            }
        }
    }
    set items [dict get $fakefs items]
    set p [lindex $args 0]
    switch -- $op {
        isdir { return [expr {$p eq "/" || ([dict exists $items $p] && [lindex [dict get $items $p] 0] eq "d")}] }
        exists { return [expr {$p eq "/" || [dict exists $items $p]}] }
        readable { return [Fs isdir $p] }
        home - pwd { return [dict get $fakefs home] }
        volumes { return / }
        normalize {
            # The paths of fakefs are not on the disk: . and .. go by text.
            set out {}
            foreach part [file split $p] {
                switch -- $part {
                    / - . {}
                    .. { set out [lrange $out 0 end-1] }
                    default { lappend out $part }
                }
            }
            return /[join $out /]
        }
        size { return [expr {[lindex [dict get $items $p] 0] eq "f" ? [lindex [dict get $items $p] 1] : 0}] }
        mtime { return [lindex [dict get $items $p] end] }
        glob {
            lassign $args dir type pat
            set out {}
            dict for {path v} $items {
                if {[file dirname $path] ne $dir} continue
                if {$type ne "" && [lindex $v 0] ne $type} continue
                if {[string match $pat [file tail $path]]} { lappend out [file tail $path] }
            }
            return $out
        }
    }
}

proc ::ztk::dialog::NeedFiles {} {
    if {[info commands glob] eq "" || [catch {pwd}]} {
        return -code error "the file dialogs need the file capability"
    }
}

proc ::ztk::dialog::FileDialog {kind args} {
    # With the windowing system aqua the dialogs take the options of the
    # dialogs of Tk on macOS, in their order: -message, the text above
    # the files, and -command, a command that gets the result (ztk#1851).
    if {[tk windowingsystem] eq "aqua"} {
        switch -- $kind {
            open { set defaults [list -defaultextension "" -filetypes "" -initialdir "" -initialfile "" -message "" -multiple 0 -parent . -title [Mc Open] -typevariable "" -command ""] }
            save { set defaults [list -defaultextension "" -filetypes "" -initialdir "" -initialfile "" -message "" -parent . -title [Mc "Save As"] -typevariable "" -command "" -confirmoverwrite 1] }
            dir { set defaults [list -initialdir "" -message "" -mustexist 0 -parent . -title [Mc "Choose Directory"] -command ""] }
        }
        # Tk 9 on macOS gives the options in the order of their names.
        if {[lindex [split [info tclversion] .] 0] >= 9} {
            set sorted {}
            foreach pair [lsort -index 0 [lmap {k v} $defaults {list $k $v}]] { lappend sorted {*}$pair }
            set defaults $sorted
        }
    } else {
        switch -- $kind {
            open { set defaults [list -defaultextension "" -filetypes "" -initialdir "" -initialfile "" -multiple 0 -parent . -title [Mc Open] -typevariable ""] }
            save { set defaults [list -confirmoverwrite 1 -defaultextension "" -filetypes "" -initialdir "" -initialfile "" -parent . -title [Mc "Save As"] -typevariable ""] }
            dir { set defaults [list -initialdir "" -mustexist 0 -parent . -title [Mc "Choose Directory"]] }
        }
    }
    # With tk_strictMotif, an open and a save are the dialog in the style
    # of Motif (library/xmfbox.tcl), as in Tk.
    # Tk on macOS has its own dialogs, with no dialog of Motif.
    if {$kind ne "dir" && [info exists ::tk_strictMotif] && $::tk_strictMotif && [tk windowingsystem] ne "aqua"} {
        return [::tk::MotifFDialog $kind {*}$args]
    }
    set opts [Options $defaults $args]
    set filters {}
    if {[dict exists $opts -filetypes]} { set filters [Filters [dict get $opts -filetypes]] }
    NeedFiles
    variable fd
    array unset fd
    set fd(kind) $kind
    set fd(opts) $opts
    set fd(filters) $filters
    set dir [dict get $opts -initialdir]
    if {$dir eq "" || ![Fs isdir $dir]} { set dir [StartDir] }
    set fd(dir) [Fs normalize $dir]
    set fd(name) [expr {[dict exists $opts -initialfile] ? [dict get $opts -initialfile] : ""}]
    # The name of a folder dialog is the folder that OK gives: at first
    # the open folder, as in Tk.
    if {$kind eq "dir"} { set fd(name) $fd(dir) }
    set fd(filter) 0
    if {[dict exists $opts -typevariable] && [dict get $opts -typevariable] ne ""} {
        upvar #0 [dict get $opts -typevariable] tv
        if {[info exists tv]} {
            set k [lsearch -exact [dict keys $filters] $tv]
            if {$k >= 0} { set fd(filter) $k }
        }
    }
    # The device button of the box ends its wait with fd(device) set;
    # then the picker of the device runs here, in the call of the
    # command. A cancel of the picker shows the box again.
    while 1 {
        set fd(device) ""
        set w [FileBox [dict get $opts -parent] [dict get $opts -title]]
        set r [Wait $w $w.name.e [expr {$kind eq "open" && [dict get $opts -multiple]}]]
        if {$fd(device) eq ""} { break }
        set r [DevicePick]
        if {[llength $r]} { break }
    }
    if {$r ne "" && [dict exists $opts -typevariable] && [dict get $opts -typevariable] ne "" && [llength $filters]} {
        upvar #0 [dict get $opts -typevariable] tv
        set tv [lindex [dict keys $filters] $fd(filter)]
    }
    if {[dict exists $opts -command] && [dict get $opts -command] ne ""} {
        uplevel #0 [list {*}[dict get $opts -command] $r]
    }
    return $r
}

# The first folder of a dialog with no -initialdir: the current folder,
# or with a device of files (the web build), `tk documents`.
proc ::ztk::dialog::StartDir {} {
    if {![info exists ::ztk::dialog::fakefs] && [llength [info commands ::ztk::priv::filedevice]]
            && ![catch {tk documents} d] && $d ne "" && [Fs isdir $d]} {
        return $d
    }
    return [Fs pwd]
}

# A save gets the extension of -defaultextension, or of the filter, when
# its name has none.
proc ::ztk::dialog::SaveExt {path} {
    variable fd
    set ext [dict get $fd(opts) -defaultextension]
    # With no -defaultextension, the extension is the first one of the
    # filter, as Tk guesses it on Unix.
    if {$ext eq "" && [llength $fd(filters)]} {
        # By place in the list: two filters can have one name.
        set p [lindex $fd(filters) [expr {2 * $fd(filter) + 1}] 0]
        if {[string match {\*.*} $p] && ![string match {*[*?[]*} [string range $p 2 end]]} {
            set ext [string range $p 1 end]
        }
    }
    if {$ext ne "" && [file extension $path] eq ""} {
        if {[string index $ext 0] ne "."} { set ext .$ext }
        append path $ext
    }
    return $path
}

# The device button of the box (the web build): it ends the wait, and
# FileDialog then runs DevicePick. A save needs a name.
proc ::ztk::dialog::FileDevice {w} {
    variable fd
    if {$fd(kind) eq "save"} {
        set name [file tail $fd(name)]
        if {$name eq ""} { bell; focus $w.name.e; return }
        set fd(device) [SaveExt $name]
    } else {
        set fd(device) 1
    }
    set ::ztk::dialog::answer ""
}

# The picker of the device (::ztk::priv::filedevice): an open gives the
# paths in /picked of the files that the reader picks, with the patterns
# of all the filters as the types of the input; a save gives a path in
# /downloads, which the page downloads or writes to the file of the save
# dialog of the browser when the script closes it.
proc ::ztk::dialog::DevicePick {} {
    variable fd
    if {$fd(kind) eq "save"} {
        return [::ztk::priv::filedevice save $fd(device)]
    }
    # `*` and `*.*` give any file, as an input with no accept does.
    set accept {}
    set any 0
    foreach {name pats} $fd(filters) {
        foreach p $pats {
            if {$p in {* *.*}} {
                set any 1
            } elseif {[string match {\*.*} $p]} {
                lappend accept [string range $p 1 end]
            }
        }
    }
    if {$any} { set accept {} }
    set multiple [dict get $fd(opts) -multiple]
    set r [::ztk::priv::filedevice open [join $accept ,] $multiple]
    return [expr {$multiple ? $r : [lindex $r 0]}]
}

proc ::ztk::dialog::tk_getOpenFile {args} { return [::ztk::dialog::FileDialog open {*}$args] }
proc ::ztk::dialog::tk_getSaveFile {args} { return [::ztk::dialog::FileDialog save {*}$args] }
proc ::ztk::dialog::tk_chooseDirectory {args} { return [::ztk::dialog::FileDialog dir {*}$args] }

# Where the backend has no file dialog, the dialog that ztk draws is
# ::tk::dialog::file::, as on X11 in Tk, and the scripts and the tests of
# Tk find it there.
if {!$::ztk::dialog::nativefiles} {
    namespace eval ::tk::dialog::file {}
    proc ::tk::dialog::file:: {type args} {
        return [::ztk::dialog::FileDialog $type {*}$args]
    }
}

# The file box: a bar with the button of the parent folder and a button
# for each folder of the path, the places at the left, and the list of
# the folder, with an icon, the size, and the time of the last change of
# each item. A click on a heading sorts the list; a second click turns
# the order. Each part has a name for a screen reader, and each action
# has a key: Return opens a folder or takes the file, BackSpace in the
# list and Alt-Up go to the parent folder, Control-l goes to the name,
# Control-h shows or hides the hidden files, and Tab in the name
# completes a name of the folder. A path in the name, such as /tmp or
# ../src, opens its folder with Return.
proc ::ztk::dialog::FileBox {parent title} {
    variable fd
    FileIcons
    foreach {k v} {hidden 0 sort name rev 0} { if {![info exists fd($k)]} { set fd($k) $v } }
    # The names of Tk: the dialog is __tk_filedialog, or __tk_choosedir for
    # a folder, under its parent, and the array ::tk::dialog::file::NAME
    # has the buttons and the entry.
    set name [expr {$fd(kind) eq "dir" ? "__tk_choosedir" : "__tk_filedialog"}]
    set w [Toplevel [expr {$parent eq "." ? ".$name" : "$parent.$name"}] $parent $title]
    bind $w <Key-Escape> [list $w.__cancel invoke]
    set ok [expr {$fd(kind) eq "save" ? "Save" : ($fd(kind) eq "dir" ? "Choose" : "Open")}]

    # The name and the filter: first in the order of Tab.
    frame $w.name
    label $w.name.l -text [Mc [expr {$fd(kind) eq "dir" ? "Folder:" : "Name:"}]]
    entry $w.name.e -textvariable ::ztk::dialog::fd(name)
    Name $w.name.e [Mc [expr {$fd(kind) eq "dir" ? "Folder name" : "File name"}]] \
        [Mc "Type a name, or a path and Return to open a folder. Tab completes."]
    pack $w.name.l -side left
    pack $w.name.e -side left -fill x -expand 1 -padx {8 0}
    if {[llength $fd(filters)]} {
        set fd(filtername) [lindex [dict keys $fd(filters)] $fd(filter)]
        ttk::combobox $w.name.f -state readonly -width 14 -values [dict keys $fd(filters)] -textvariable ::ztk::dialog::fd(filtername)
        Name $w.name.f [Mc "File type"]
        bind $w.name.f <<ComboboxSelected>> [list ::ztk::dialog::FileFilter $w]
        pack $w.name.f -side left -padx {8 0}
    }

    # The list of the folder and the places.
    frame $w.main
    frame $w.main.list
    set t $w.main.list.t
    set mode [expr {$fd(kind) eq "open" && [dict get $fd(opts) -multiple] ? "extended" : "browse"}]
    ttk::treeview $t -columns {size modified} -height 12 -selectmode $mode \
        -yscrollcommand [list ::ztk::dialog::Scroll $w.main.list.s]
    if {$fd(kind) eq "dir"} { $t configure -displaycolumns {modified} }
    $t column #0 -width 260 -stretch 1
    $t column size -width 90 -anchor e -stretch 0
    $t column modified -width 140 -stretch 0
    foreach {col text} {#0 Name size Size modified Modified} {
        $t heading $col -text [Mc $text] -command [list ::ztk::dialog::FileSort $w $col]
    }
    ttk::scrollbar $w.main.list.s -command [list $t yview]
    frame $w.main.list.foot
    ttk::checkbutton $w.main.list.foot.hidden -text [Mc "Show hidden files"] \
        -variable ::ztk::dialog::fd(hidden) -command [list ::ztk::dialog::FileList $w]
    label $w.main.list.foot.count -textvariable ::ztk::dialog::fd(count) -anchor e
    ::ztk::class $w.main.list.foot.count add muted
    pack $w.main.list.foot.hidden -side left
    pack $w.main.list.foot.count -side right
    pack $w.main.list.foot -side bottom -fill x -pady {6 0}
    pack $w.main.list.s -side right -fill y
    pack $t -side left -fill both -expand 1

    set p $w.main.places
    ttk::treeview $p -show tree -selectmode browse -height 12
    $p column #0 -width 130
    Name $p [Mc "Places"]
    foreach {text path} [FilePlaces] {
        $p insert {} end -text $text -image ::ztk::dialog::folderIcon -values [list $path]
    }
    bind $p <<TreeviewSelect>> [list ::ztk::dialog::FilePlace $w]
    pack $p -side left -fill y -padx {0 12}
    pack $w.main.list -side left -fill both -expand 1

    # The path bar.
    frame $w.path
    ttk::button $w.path.up -text "↑" -width 3 -command [list ::ztk::dialog::FileUp $w]
    Name $w.path.up [Mc "Parent folder"] "Alt-Up"
    frame $w.path.c
    pack $w.path.up -side left
    pack $w.path.c -side left -fill x -expand 1 -padx {8 0}

    Buttons $w [list cancel Cancel ok $ok] ok
    $w.bot.ok configure -command [list ::ztk::dialog::FileOk $w]
    # With a device of files (the web build), the files of the computer
    # or the phone are a button away: an open picks one there, and a
    # save downloads the file or saves it there.
    if {$fd(kind) ne "dir" && [llength [info commands ::ztk::priv::filedevice]]} {
        set text [expr {$fd(kind) eq "open" ? "From device…" : "Save to device…"}]
        button $w.bot.device -text [Mc $text] -command [list ::ztk::dialog::FileDevice $w]
        Name $w.bot.device [Mc $text] [Mc [expr {$fd(kind) eq "open" ? "Pick a file of this device" : "Download the file, or save it in a folder of this device"}]]
        pack $w.bot.device -side left
    }
    $w.bot.cancel configure -command [list set ::ztk::dialog::answer ""]
    upvar #0 ::tk::dialog::file::$name data
    set data(okBtn) $w.bot.ok
    set data(cancelBtn) $w.bot.cancel
    set data(ent) $w.name.e
    pack $w.path -side top -fill x -padx 16 -pady {14 8}
    pack $w.name -side bottom -fill x -padx 16 -pady 6
    pack $w.main -side top -fill both -expand 1 -padx 16

    bind $t <<TreeviewSelect>> [list ::ztk::dialog::FilePick $w]
    bind $t <Double-Button-1> [list ::ztk::dialog::FileOpen $w]
    bind $t <Key-Return> "[list ::ztk::dialog::FileOpen $w]; break"
    bind $t <Key-BackSpace> "[list ::ztk::dialog::FileUp $w]; break"
    bind $w.name.e <Key-Return> "[list ::ztk::dialog::FileOk $w]; break"
    bind $w.name.e <Key-Tab> "if {\[[list ::ztk::dialog::FileComplete $w]\]} break"
    bind $w <Alt-Key-Up> [list ::ztk::dialog::FileUp $w]
    bind $w <Control-Key-l> "[list focus $w.name.e]; [list $w.name.e selection range 0 end]; break"
    bind $w <Control-Key-h> "set ::ztk::dialog::fd(hidden) \[expr {!\$::ztk::dialog::fd(hidden)}\]; [list ::ztk::dialog::FileList $w]; break"
    FileList $w
    # A save selects the name without its extension, so typing replaces it.
    if {$fd(kind) eq "save" && $fd(name) ne ""} {
        $w.name.e selection range 0 [string length [file rootname $fd(name)]]
        $w.name.e icursor [string length [file rootname $fd(name)]]
    }
    return $w
}

# Sets a scrollbar that may be gone: the list can call it after the
# dialog closed.
proc ::ztk::dialog::Scroll {s args} {
    if {[winfo exists $s]} { $s set {*}$args }
}

# Gives a widget a name and a description for a screen reader.
proc ::ztk::dialog::Name {path name {description ""}} {
    set a [list -name $name]
    if {$description ne ""} { lappend a -description $description }
    catch {::ztk::accessible $path {*}$a}
}

# The icons of the list: a folder and a page, 16 pixels.
proc ::ztk::dialog::FileIcons {} {
    if {"::ztk::dialog::folderIcon" in [image names]} { return }
    set f [image create photo ::ztk::dialog::folderIcon -width 16 -height 16]
    $f put #c98f22 -to 1 2 7 4
    $f put #c98f22 -to 1 4 15 14
    $f put #f0b84c -to 2 5 14 13
    set d [image create photo ::ztk::dialog::fileIcon -width 16 -height 16]
    $d put #7d838c -to 3 1 13 15
    $d put #ffffff -to 4 2 12 14
    foreach y {5 8 11} { $d put #a9aeb6 -to 6 $y 11 [expr {$y + 1}] }
}

# The places: the home folder and its usual folders that exist, and the
# root of each volume. A documents folder out of the home folder (`tk
# documents` of a phone or a page) comes first, and with a device of
# files (the web build) the folders of the files of the device follow
# it: /picked and /downloads, when they exist.
proc ::ztk::dialog::FilePlaces {} {
    set out {}
    if {![info exists ::ztk::dialog::fakefs] && ![catch {tk documents} d] && $d ne "" && [Fs isdir $d]
            && ([catch {Fs home} home] || [string first [Fs normalize $home]/ [Fs normalize $d]] != 0)} {
        lappend out [Mc Documents] $d
        if {[llength [info commands ::ztk::priv::filedevice]]} {
            foreach {text p} {"From device" /picked Downloads /downloads} {
                if {[Fs isdir $p]} { lappend out [Mc $text] $p }
            }
        }
    }
    if {![catch {Fs home} home] && [Fs isdir $home]} {
        lappend out [Mc Home] $home
        foreach d {Desktop Documents Downloads Pictures Music Videos} {
            if {[Fs isdir [file join $home $d]]} { lappend out [Mc $d] [file join $home $d] }
        }
    }
    foreach v [Fs volumes] {
        lappend out [expr {$v eq "/" ? [Mc Computer] : $v}] $v
    }
    return $out
}

# Fills the list: the folders first, then the files that match the
# filter, each group in the order of the sort. A folder dialog lists
# folders only. Then the path bar, the count, and the names for a screen
# reader follow the folder.
proc ::ztk::dialog::FileList {w} {
    variable fd
    set t $w.main.list.t
    $t delete [$t children {}]
    set globs [expr {$fd(hidden) ? {* .*} : {*}}]
    set dirs {}
    foreach g $globs {
        foreach d [Fs glob $fd(dir) d $g] {
            if {$d ni {. ..}} { lappend dirs [FileRow $fd(dir) $d] }
        }
    }
    set files {}
    if {$fd(kind) ne "dir"} {
        set pats *
        if {[llength $fd(filters)]} { set pats [lindex [dict values $fd(filters)] $fd(filter)] }
        set nocase [expr {$::tcl_platform(platform) eq "windows" ? "-nocase" : "-exact"}]
        foreach g $globs {
            foreach f [Fs glob $fd(dir) f $g] {
                foreach p $pats {
                    if {$p eq "*" || [string match {*}[expr {$nocase eq "-nocase" ? "-nocase" : ""}] $p $f]} {
                        lappend files [FileRow $fd(dir) $f]
                        break
                    }
                }
            }
        }
    }
    set first ""
    foreach {kind rows} [list dir [FileOrder [lsort -unique $dirs]] file [FileOrder [lsort -unique $files]]] {
        foreach r $rows {
            lassign $r name size mtime
            set id [$t insert {} end -text $name -image [expr {$kind eq "dir" ? "::ztk::dialog::folderIcon" : "::ztk::dialog::fileIcon"}] -tags $kind \
                -values [list [expr {$kind eq "dir" ? "" : [FileSize $size]}] [FileTime $mtime]]]
            if {$first eq ""} { set first $id }
            if {$name eq $fd(name)} { $t selection set $id; $t see $id }
        }
    }
    if {$first ne "" && [$t focus] eq ""} { $t focus $first }
    foreach {col text} {#0 Name size Size modified Modified} {
        if {$col eq [expr {$fd(sort) eq "name" ? "#0" : $fd(sort)}]} { append text [expr {$fd(rev) ? " ↓" : " ↑"}] }
        $t heading $col -text $text
    }
    set nd [llength $dirs]
    set nf [llength $files]
    set fd(count) [expr {$fd(kind) eq "dir" ? [Count $nd folder] : "[Count $nd folder], [Count $nf file]"}]
    Name $t [Mc "Files in [file tail $fd(dir)]"] $fd(count)
    FileCrumbs $w
}

proc ::ztk::dialog::Count {n what} {
    return "$n [Mc [expr {$n == 1 ? $what : "${what}s"}]]"
}

# One row of the list: the name, the size, and the time of the change.
# An item that cannot be read, such as a link to nothing, has 0 and 0.
proc ::ztk::dialog::FileRow {dir name} {
    set p [file join $dir $name]
    if {[catch {Fs size $p} size]} { set size 0 }
    if {[catch {Fs mtime $p} mtime]} { set mtime 0 }
    return [list $name $size $mtime]
}

proc ::ztk::dialog::FileOrder {rows} {
    variable fd
    set rows [lsort -dictionary -index 0 $rows]
    switch -- $fd(sort) {
        size { set rows [lsort -integer -index 1 $rows] }
        modified { set rows [lsort -integer -index 2 $rows] }
    }
    return [expr {$fd(rev) ? [lreverse $rows] : $rows}]
}

proc ::ztk::dialog::FileSort {w col} {
    variable fd
    set key [expr {$col eq "#0" ? "name" : $col}]
    if {$fd(sort) eq $key} { set fd(rev) [expr {!$fd(rev)}] } else { set fd(sort) $key; set fd(rev) 0 }
    FileList $w
}

# A size in bytes, kB, MB, GB, or TB, in powers of 1000.
proc ::ztk::dialog::FileSize {n} {
    if {$n < 1000} { return [Count $n byte] }
    foreach u {kB MB GB TB} {
        set n [expr {$n / 1000.0}]
        if {$n < 999.5 || $u eq "TB"} { return [format [expr {$n < 9.95 ? "%.1f %s" : "%.0f %s"}] $n $u] }
    }
}

# A time as a date and the hour. With no clock command (no capability
# clock), the date is in UTC from the count of days.
proc ::ztk::dialog::FileTime {t} {
    if {$t == 0} { return "" }
    if {[info commands ::clock] ne "" && ![catch {clock format $t -format "%Y-%m-%d %H:%M"} s]} { return $s }
    set z [expr {$t / 86400 + 719468}]
    set s [expr {$t % 86400}]
    set era [expr {$z / 146097}]
    set doe [expr {$z - $era * 146097}]
    set yoe [expr {($doe - $doe / 1460 + $doe / 36524 - $doe / 146096) / 365}]
    set doy [expr {$doe - (365 * $yoe + $yoe / 4 - $yoe / 100)}]
    set mp [expr {(5 * $doy + 2) / 153}]
    set d [expr {$doy - (153 * $mp + 2) / 5 + 1}]
    set m [expr {$mp < 10 ? $mp + 3 : $mp - 9}]
    set y [expr {$yoe + $era * 400 + ($m <= 2)}]
    return [format "%04d-%02d-%02d %02d:%02d UTC" $y $m $d [expr {$s / 3600}] [expr {$s % 3600 / 60}]]
}

# The path bar: a button for each folder of the path, the last one the
# current folder. A long path shows its last four folders after a "…"
# button, which opens the folder above them.
proc ::ztk::dialog::FileCrumbs {w} {
    variable fd
    variable traps
    set c $w.path.c
    foreach b [winfo children $c] { destroy $b }
    set parts [file split $fd(dir)]
    set from [expr {max(0, [llength $parts] - 4)}]
    set i 0
    if {$from > 0} {
        ttk::button $c.b$i -text "…" -width 2 -command [list ::ztk::dialog::FileGo $w [file join {*}[lrange $parts 0 [expr {$from - 1}]]]]
        Name $c.b$i [Mc "Folders above"]
        pack $c.b$i -side left -padx {0 4}
        incr i
    }
    for {set k $from} {$k < [llength $parts]} {incr k} {
        set path [file join {*}[lrange $parts 0 $k]]
        set text [lindex $parts $k]
        ttk::button $c.b$i -text $text -command [list ::ztk::dialog::FileGo $w $path]
        Name $c.b$i [Mc "Folder $text"] $path
        if {$k == [llength $parts] - 1} { ::ztk::class $c.b$i add primary }
        pack $c.b$i -side left -padx {0 4}
        incr i
    }
    # A dialog that keeps Tab inside gets its binding on the new buttons.
    if {[info exists traps] && $w in $traps} {
        foreach b [winfo children $c] {
            set tags [bindtags $b]
            set k [lsearch -exact $tags [winfo toplevel $b]]
            if {$k < 0} { set k end }
            bindtags $b [linsert $tags $k $w]
        }
    }
}

proc ::ztk::dialog::FileGo {w dir} {
    variable fd
    if {![Fs isdir $dir]} { bell; return }
    # A folder that cannot be read stays closed, with a message, as in Tk.
    if {![Fs readable $dir]} {
        tk_messageBox -parent $w -icon warning -type ok \
            -message [format [Mc "Cannot read the folder \"%s\"."] $dir]
        return
    }
    set fd(dir) [Fs normalize $dir]
    set fd(name) [expr {$fd(kind) eq "dir" ? $fd(dir) : ""}]
    $w.main.list.t focus {}
    FileList $w
}

proc ::ztk::dialog::FilePlace {w} {
    set p $w.main.places
    set id [$p selection]
    if {[llength $id] != 1} { return }
    FileGo $w [lindex [$p item $id -values] 0]
}

proc ::ztk::dialog::FileFilter {w} {
    variable fd
    set fd(filter) [lsearch -exact [dict keys $fd(filters)] $fd(filtername)]
    FileList $w
}

proc ::ztk::dialog::FilePick {w} {
    variable fd
    set t $w.main.list.t
    set names {}
    foreach id [$t selection] {
        if {[$t tag has dir $id] && $fd(kind) ne "dir"} { continue }
        lappend names [$t item $id -text]
    }
    if {[llength $names] == 1} {
        set fd(name) [lindex $names 0]
    } elseif {[llength $names] > 1} {
        set fd(name) $names
    }
}

proc ::ztk::dialog::FileUp {w} {
    variable fd
    set old [file tail $fd(dir)]
    FileGo $w [file dirname $fd(dir)]
    # The folder that was open stays selected, so Return goes back.
    set t $w.main.list.t
    foreach id [$t children {}] {
        if {[$t item $id -text] eq $old} { $t selection set $id; $t focus $id; $t see $id; break }
    }
    set fd(name) [expr {$fd(kind) eq "dir" ? $old : ""}]
}

# A double click or Return in the list: a folder opens, and a file is
# the answer.
proc ::ztk::dialog::FileOpen {w} {
    variable fd
    set t $w.main.list.t
    set ids [$t selection]
    if {[llength $ids] == 0 && [$t focus] ne ""} { set ids [list [$t focus]] }
    if {[llength $ids] != 1} {
        if {[llength $ids] > 1} { FileOk $w }
        return
    }
    set n [$t item [lindex $ids 0] -text]
    if {[$t tag has dir [lindex $ids 0]]} {
        FileGo $w [file join $fd(dir) $n]
        set first [lindex [$t children {}] 0]
        if {$first ne ""} { $t selection set $first; $t focus $first }
        return
    }
    set fd(name) $n
    FileOk $w
}

# Tab in the name: completes the name from the items of its folder. It
# gives 1 when it added text; else Tab moves the focus.
proc ::ztk::dialog::FileComplete {w} {
    variable fd
    set text $fd(name)
    if {$text eq "" || [llength $text] != 1} { return 0 }
    set sub [file dirname $text]
    set pre [file tail $text]
    if {[string index $text end] eq "/"} { set sub $text; set pre "" }
    set base [file join $fd(dir) $sub]
    set m [Fs glob $base "" $pre*]
    if {$fd(kind) eq "dir"} { set m [Fs glob $base d $pre*] }
    if {![llength $m]} { bell; return 0 }
    set common [lindex $m 0]
    foreach x $m {
        while {![string match [string map {* \\* ? \\? [ \\[ ] \\] \\ \\\\} $common]* $x]} { set common [string range $common 0 end-1] }
    }
    if {[llength $m] == 1 && [Fs isdir [file join $base $common]]} { append common / }
    set new [expr {$sub eq "." && [string index $text 0] ne "." ? $common : [file join $sub $common]}]
    if {[string index $common end] eq "/" && [string index $new end] ne "/"} { append new / }
    if {$new eq $text} { bell; return 0 }
    set fd(name) $new
    $w.name.e icursor end
    return 1
}

proc ::ztk::dialog::FileOk {w} {
    variable fd
    set opts $fd(opts)
    if {$fd(kind) eq "dir"} {
        # An empty name gives no folder, as in Tk.
        if {$fd(name) eq ""} { return }
        set path [file join $fd(dir) $fd(name)]
        if {[dict get $opts -mustexist] && ![Fs isdir $path]} { return }
        set ::ztk::dialog::answer [Fs normalize $path]
        return
    }
    if {$fd(name) eq ""} { return }
    if {$fd(kind) eq "open" && [dict get $opts -multiple]} {
        set out {}
        foreach n $fd(name) { lappend out [Fs normalize [file join $fd(dir) $n]] }
        set ::ztk::dialog::answer $out
        return
    }
    set path [file join $fd(dir) $fd(name)]
    if {[Fs isdir $path]} {
        FileGo $w $path
        return
    }
    if {$fd(kind) eq "open" && ![Fs exists $path]} {
        tk_messageBox -parent $w -icon warning -type ok \
            -message [format [Mc "The file \"%s\" does not exist."] $path]
        return
    }
    if {$fd(kind) eq "save"} {
        set path [SaveExt $path]
        if {[Fs exists $path] && [dict get $opts -confirmoverwrite]} {
            # The question is a second dialog; it has its own answer.
            set keep $::ztk::dialog::answer
            set r [tk_messageBox -parent $w -icon warning -type yesno -default no \
                -message "[file tail $path] already exists." -detail "Do you want to replace it?"]
            set ::ztk::dialog::answer $keep
            if {$r ne "yes"} { return }
        }
    }
    set ::ztk::dialog::answer [Fs normalize $path]
}

