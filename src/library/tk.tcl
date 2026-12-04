# The names that a Tk script expects at the start: the package Tk, the
# variables tk_version and tk_patchLevel, and the small commands of the
# Tk library that a well-known app calls. src/cmds.zig evaluates this
# file after the commands of ztk. The Tk release follows the Tcl
# release of the interp: Tk 9.1.0 with Tcl 9.1 (the default of the ztk
# program), and Tk 8.6.16 with Tcl 8.6 (ztk --tcl 8.6). Tk 9 also gives
# the package under the name tk.
# SPDX-License-Identifier: BSD-2-Clause

if {[string match 9.* [info tclversion]]} {
    set ::tk_version 9.1
    set ::tk_patchLevel 9.1.0
    package provide Tk 9.1.0
    package provide tk 9.1.0
} else {
    set ::tk_version 8.6
    set ::tk_patchLevel 8.6.16
    package provide Tk 8.6.16
}

namespace eval ::tk {}

# Gives the text with no ampersand and the index of the character after
# the first single ampersand, or -1. A double ampersand is one literal
# ampersand. For example, "&File" gives {File 0}.
proc ::tk::UnderlineAmpersand {text} {
    set out ""
    set idx -1
    set n [string length $text]
    for {set i 0} {$i < $n} {incr i} {
        set c [string index $text $i]
        if {$c eq "&"} {
            if {[string index $text [expr {$i + 1}]] eq "&"} {
                append out &
                incr i
                continue
            }
            if {$idx < 0} {set idx [string length $out]}
            continue
        }
        append out $c
    }
    return [list $out $idx]
}

# Sets -text and -underline of a widget from a text with an ampersand.
proc ::tk::SetAmpText {widget text} {
    lassign [UnderlineAmpersand $text] t idx
    $widget configure -text $t -underline $idx
}

# Makes a widget of a class with a -text that has an ampersand. Alt and
# the underlined letter invoke the widget. Gives the path.
proc ::tk::AmpWidget {class path args} {
    set opts {}
    foreach {k v} $args {
        if {$k eq "-text"} {
            lassign [UnderlineAmpersand $v] t idx
            lappend opts -text $t -underline $idx
        } else {
            lappend opts $k $v
        }
    }
    $class $path {*}$opts
    if {$class in {button ttk::button checkbutton ttk::checkbutton radiobutton ttk::radiobutton}} {
        bind $path <<AltUnderlined>> [list $path invoke]
    }
    return $path
}

# Runs a menu command with a -label that has an ampersand: for example
# `::tk::AmpMenuArgs .m add command -label &Open`.
proc ::tk::AmpMenuArgs {widget add type args} {
    set opts {}
    foreach {k v} $args {
        if {$k eq "-label"} {
            lassign [UnderlineAmpersand $v] t idx
            lappend opts -label $t -underline $idx
        } else {
            lappend opts $k $v
        }
    }
    $widget $add $type {*}$opts
}

proc ::tk::mc {args} {
    uplevel 1 [list ::msgcat::mc {*}$args]
}

# Puts a toplevel at the center of the screen, at the pointer
# (place "pointer"), or at the center of a widget (place "widget").
proc ::tk::PlaceWindow {w {place ""} {anchor ""}} {
    update idletasks
    set ww [winfo reqwidth $w]
    set wh [winfo reqheight $w]
    if {$place eq "pointer"} {
        set x [expr {[winfo pointerx $w] - $ww / 2}]
        set y [expr {[winfo pointery $w] - $wh / 2}]
    } elseif {$place eq "widget" && [winfo exists $anchor] && [winfo ismapped $anchor]} {
        set x [expr {[winfo rootx $anchor] + ([winfo width $anchor] - $ww) / 2}]
        set y [expr {[winfo rooty $anchor] + ([winfo height $anchor] - $wh) / 2}]
    } else {
        set x [expr {([winfo screenwidth $w] - $ww) / 2}]
        set y [expr {([winfo screenheight $w] - $wh) / 2}]
    }
    wm geometry $w +[expr {max($x, 0)}]+[expr {max($y, 0)}]
    wm deiconify $w
}

# The two deltas in the %D of <TouchpadScroll>, as a list: the manual
# page of bind in Tk 9 puts X in the high 16 bits and Y in the low 16
# bits, each with its sign.
proc ::tk::PreciseScrollDeltas {packed} {
    # The flip of the top bit turns the low half into an offset from 0x8000.
    set y [expr {(($packed & 0xffff) ^ 0x8000) - 0x8000}]
    return [list [expr {$packed >> 16}] $y]
}

# Moves the focus to a widget, and selects all the text of an entry.
proc ::tk::TabToWindow {w} {
    focus $w
    if {[winfo class $w] in {Entry TEntry Spinbox TSpinbox TCombobox}} {
        $w selection range 0 end
        $w icursor end
    }
}

proc ::tk_textCopy {w} {event generate $w <<Copy>>}
proc ::tk_textCut {w} {event generate $w <<Cut>>}
proc ::tk_textPaste {w} {event generate $w <<Paste>>}

# The bell of the display. ztk has no sound, so it does nothing.
proc ::bell {args} {
    foreach {k v} $args {
        if {$k ni {-displayof -nice}} {
            return -code error "bad option \"$k\": must be -displayof or -nice"
        }
    }
}

namespace eval ::ttk {}

# The cursor of a name of ttk: busy, text, link, and the other names of
# the ttk::cursor manual page. Other names are cursors of Tk already.
proc ::ttk::cursor {name} {
    set map {
        standard left_ptr busy watch wait watch text xterm link hand2
        crosshair crosshair hresize sb_h_double_arrow vresize sb_v_double_arrow
        nresize top_side sresize bottom_side eresize right_side wresize left_side
        neresize top_right_corner nwresize top_left_corner
        seresize bottom_right_corner swresize bottom_left_corner
        move fleur none none
    }
    if {[dict exists $map $name]} {return [dict get $map $name]}
    return $name
}

proc ::ttk::setCursor {w name} {
    $w configure -cursor [::ttk::cursor $name]
}

proc ::ttk::saveCursor {w var name} {
    upvar 1 $var saved
    set saved [$w cget -cursor]
    $w configure -cursor [::ttk::cursor $name]
}

# The state array of the Tk library. Old scripts reach it as the global
# tkPriv after ::tk::unsupported::ExposePrivateVariable.
namespace eval ::tk {
    variable Priv
    array set Priv {}
}
namespace eval ::tk::unsupported {}

proc ::tk::unsupported::ExposePrivateVariable {args} {
    foreach name $args {
        if {$name eq "tkPriv"} {
            uplevel #0 [list upvar #0 ::tk::Priv tkPriv]
        }
    }
}

proc ::tk::unsupported::ExposePrivateCommand {args} {}

# `tk` is an ensemble, as in Tk: each subcommand is a command of the
# namespace ::tk, and a script can add one to the map. The command of
# ztk (`tk_core`) has appdata, insets, scaling, touchscreen, and
# windowingsystem; the others are Tcl.
namespace eval ::ztk::priv {
    variable tkstate
    # The name of the app starts as the name of ".": the name of the
    # script, as in wish.
    array set tkstate [list appname [winfo name .] useinputmethods 0]
    variable busy [dict create]
    variable fontchooser
    array set fontchooser {-parent . -title {} -font TkDefaultFont -command {} -visible 0}
}
rename ::tk ::ztk::priv::tk_core
# The error of a wrong count of arguments, as Tcl_WrongNumArgs gives it.
proc ::ztk::priv::wrongargs {usage} {
    return -level 2 -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"$usage\""
}
# `-displayof WINDOW` at the start of ARGS: checks the window, and gives
# the other words.
proc ::ztk::priv::displayof {argsVar} {
    upvar 1 $argsVar a
    if {[llength $a] >= 2 && [lindex $a 0] eq "-displayof"} {
        set w [lindex $a 1]
        if {![winfo exists $w]} {
            return -level 2 -code error -errorcode [list TK LOOKUP WINDOW $w] "bad window path name \"$w\""
        }
        set a [lrange $a 2 end]
    }
}
proc ::tk::scaling {args} {
    if {[llength $args] > 3} {::ztk::priv::wrongargs "tk scaling ?-displayof window? ?factor?"}
    ::ztk::priv::displayof args
    tailcall ::ztk::priv::tk_core scaling {*}$args
}
foreach sub {appdata insets touchscreen} {
    proc ::tk::$sub {args} "tailcall ::ztk::priv::tk_core $sub {*}\$args"
}
proc ::tk::windowingsystem {args} {
    if {[llength $args] == 0 && [info exists ::ztk::priv::windowingsystem]} {
        return $::ztk::priv::windowingsystem
    }
    tailcall ::ztk::priv::tk_core windowingsystem {*}$args
}
foreach sub {appname busy caret fontchooser inactive useinputmethods} {
    proc ::tk::$sub {args} "tailcall ::ztk::priv::tk_$sub {*}\$args"
}
unset sub
# The order of the map of Tk 8.6.16, then the subcommands of ztk.
namespace ensemble create -command ::tk -map {
    appname ::tk::appname busy ::tk::busy caret ::tk::caret
    inactive ::tk::inactive scaling ::tk::scaling
    useinputmethods ::tk::useinputmethods
    windowingsystem ::tk::windowingsystem fontchooser ::tk::fontchooser
    appdata ::tk::appdata insets ::tk::insets touchscreen ::tk::touchscreen
}

# `tk systray` and `tk sysnotify` of Tk 9 (the manual pages systray and
# sysnotify of Tk 9.0), only with Tcl 9: a script for Tk 8.6 adds its
# own to the map. The icon of `tk systray` is a `ztk::tray` where the
# platform has a tray (`ztk::has tray`); elsewhere the options are kept
# with no icon. Button 1 runs -button1 and the menu click runs -button3.
# `tk sysnotify` checks its words and shows nothing yet (#1065).
namespace eval ::ztk::priv {
    # The options of the icon, and the name of its ztk::tray, or {}.
    variable systray {}
    variable systray_tray {}
}

proc ::ztk::priv::systray_options {words} {
    if {[llength $words] % 2} {
        return -level 2 -code error -errorcode {TK VALUE_MISSING} "value for \"[lindex $words end]\" missing"
    }
    set out {}
    foreach {k v} $words {
        set k [tcl::prefix match -message option {-button1 -button3 -image -text} $k]
        if {$k eq "-image" && $v ni [image names]} {
            return -level 2 -code error -errorcode [list TK LOOKUP IMAGE $v] "image \"$v\" doesn't exist"
        }
        dict set out $k $v
    }
    return $out
}

proc ::ztk::priv::systray_event {action} {
    variable systray
    set key [dict get {click -button1 double -button1 menu -button3} $action]
    if {[dict exists $systray $key] && [dict get $systray $key] ne ""} {
        uplevel #0 [dict get $systray $key]
    }
}

proc ::ztk::priv::systray_apply {} {
    variable systray
    variable systray_tray
    if {$systray_tray eq ""} return
    ztk::tray configure $systray_tray -image [dict get $systray -image] -tooltip [dict get $systray -text]
}

proc ::tk::systray {args} {
    variable ::ztk::priv::systray
    variable ::ztk::priv::systray_tray
    if {[llength $args] == 0} {::ztk::priv::wrongargs "tk systray subcommand ?arg ...?"}
    set sub [tcl::prefix match -message subcommand {configure create destroy exists} [lindex $args 0]]
    set words [lrange $args 1 end]
    switch -- $sub {
        create {
            if {[dict size $systray]} {
                return -code error -errorcode {TK SYSTRAY EXISTS} "only one system tray icon is supported for each interpreter"
            }
            set opts [::ztk::priv::systray_options $words]
            if {![dict exists $opts -image]} {
                ::ztk::priv::wrongargs "tk systray create -image image ?-text text? ?-button1 callback? ?-button3 callback?"
            }
            set systray [dict merge {-image {} -text {} -button1 {} -button3 {}} $opts]
            if {[ztk::has tray]} {
                set systray_tray [ztk::tray create -image [dict get $systray -image] \
                    -tooltip [dict get $systray -text] -command {::ztk::priv::systray_event %a}]
            }
            return
        }
        configure {
            if {![dict size $systray]} {
                return -code error -errorcode {TK SYSTRAY NONE} "no system tray icon exists"
            }
            if {[llength $words] == 0} {return $systray}
            if {[llength $words] == 1} {
                return [dict get $systray [tcl::prefix match -message option {-button1 -button3 -image -text} [lindex $words 0]]]
            }
            set systray [dict merge $systray [::ztk::priv::systray_options $words]]
            ::ztk::priv::systray_apply
            return
        }
        exists {
            if {[llength $words]} {::ztk::priv::wrongargs "tk systray exists"}
            return [expr {[dict size $systray] > 0}]
        }
        destroy {
            if {[llength $words]} {::ztk::priv::wrongargs "tk systray destroy"}
            if {$systray_tray ne ""} {ztk::tray destroy $systray_tray}
            set systray {}
            set systray_tray {}
            return
        }
    }
}

proc ::tk::sysnotify {args} {
    if {[llength $args] != 2} {::ztk::priv::wrongargs "tk sysnotify title message"}
    return
}

if {[string match 9.* [info tclversion]]} {
    namespace ensemble configure ::tk -map [dict merge [namespace ensemble configure ::tk -map] \
        {systray ::tk::systray sysnotify ::tk::sysnotify}]
}

proc ::ztk::priv::tk_appname {args} {
    variable tkstate
    if {[llength $args] > 1} {::ztk::priv::wrongargs "tk appname ?newName?"}
    if {[llength $args] == 1} {set tkstate(appname) [lindex $args 0]}
    return $tkstate(appname)
}

proc ::ztk::priv::tk_inactive {args} {
    set usage "tk inactive ?-displayof window? ?reset?"
    if {[llength $args] > 3} {::ztk::priv::wrongargs $usage}
    ::ztk::priv::displayof args
    if {[llength $args] > 1} {::ztk::priv::wrongargs $usage}
    if {[llength $args] == 1} {
        tcl::prefix match -message option {reset} [lindex $args 0]
        return
    }
    return 0
}

proc ::ztk::priv::tk_useinputmethods {args} {
    variable tkstate
    set usage "tk useinputmethods ?-displayof window? ?boolean?"
    if {[llength $args] > 3} {::ztk::priv::wrongargs $usage}
    ::ztk::priv::displayof args
    if {[llength $args] > 1} {::ztk::priv::wrongargs $usage}
    if {[llength $args] == 1} {
        set v [lindex $args 0]
        if {![string is boolean -strict $v]} {
            return -code error -errorcode {TCL VALUE NUMBER} "expected boolean value but got \"$v\""
        }
        set tkstate(useinputmethods) [expr {$v ? 1 : 0}]
    }
    return $tkstate(useinputmethods)
}

# A window that does not exist, as Tk gives it.
proc ::ztk::priv::badwindow {w} {
    if {![winfo exists $w]} {
        return -level 2 -code error -errorcode [list TK LOOKUP WINDOW $w] "bad window path name \"$w\""
    }
}

# `tk caret`: the values are stored with no effect.
proc ::ztk::priv::tk_caret {args} {
    variable caret
    set usage "tk caret window ?-x x? ?-y y? ?-height height?"
    if {[llength $args] == 0} {::ztk::priv::wrongargs $usage}
    set args [lassign $args w]
    ::ztk::priv::badwindow $w
    if {![info exists caret($w)]} {set caret($w) {-height 0 -x 0 -y 0}}
    if {[llength $args] == 0} {return $caret($w)}
    set names {-x -y -height}
    if {[llength $args] == 1} {
        return [dict get $caret($w) [tcl::prefix match -message "caret option" $names [lindex $args 0]]]
    }
    if {[llength $args] % 2} {::ztk::priv::wrongargs $usage}
    set new $caret($w)
    foreach {k v} $args {
        set k [tcl::prefix match -message "caret option" $names $k]
        if {![string is entier -strict $v]} {
            return -code error -errorcode {TCL VALUE INTEGER} "expected integer but got \"$v\""
        }
        dict set new $k [expr {$v}]
    }
    set caret($w) $new
    return
}

# `tk busy`: the busy windows and their -cursor, in a dictionary. ztk
# does not block the input of a busy window.
proc ::ztk::priv::busywindow {w} {
    variable busy
    ::ztk::priv::badwindow $w
    if {![dict exists $busy $w]} {
        return -level 2 -code error -errorcode [list TK LOOKUP BUSY $w] "can't find busy window \"$w\""
    }
}

proc ::ztk::priv::tk_busy {args} {
    variable busy
    if {[llength $args] == 0} {::ztk::priv::wrongargs "tk busy options ?arg arg ...?"}
    set sub [lindex $args 0]
    if {[string index $sub 0] eq "."} {
        set args [linsert $args 0 hold]
        set sub hold
    } else {
        set sub [tcl::prefix match -message option {cget configure current forget hold status} $sub]
    }
    set args [lrange $args 1 end]
    set w [lindex $args 0]
    switch -- $sub {
        hold {
            if {[llength $args] == 0 || [llength $args] % 2 == 0} {::ztk::priv::wrongargs "tk busy hold window ?-option value ...?"}
            ::ztk::priv::badwindow $w
            if {![dict exists $busy $w]} {dict set busy $w watch}
            tailcall ::ztk::priv::busyset $w {*}[lrange $args 1 end]
        }
        forget {
            if {[llength $args] != 1} {::ztk::priv::wrongargs "tk busy forget window"}
            ::ztk::priv::busywindow $w
            dict unset busy $w
            return
        }
        status {
            if {[llength $args] != 1} {::ztk::priv::wrongargs "tk busy status window"}
            return [dict exists $busy $w]
        }
        current {
            if {[llength $args] > 1} {::ztk::priv::wrongargs "tk busy current ?pattern?"}
            set pat [expr {[llength $args] ? [lindex $args 0] : "*"}]
            return [lsearch -all -inline -glob [dict keys $busy] $pat]
        }
        cget {
            if {[llength $args] != 2} {::ztk::priv::wrongargs "tk busy cget window option"}
            ::ztk::priv::busywindow $w
            ::ztk::priv::busyoption [lindex $args 1]
            return [dict get $busy $w]
        }
        configure {
            if {[llength $args] == 0} {::ztk::priv::wrongargs "tk busy configure window ?-option value ...?"}
            ::ztk::priv::busywindow $w
            if {[llength $args] == 1} {return [list [list -cursor cursor Cursor watch [dict get $busy $w]]]}
            if {[llength $args] == 2} {
                ::ztk::priv::busyoption [lindex $args 1]
                return [list -cursor cursor Cursor watch [dict get $busy $w]]
            }
            tailcall ::ztk::priv::busyset $w {*}[lrange $args 1 end]
        }
    }
}

# The one option of a busy window, -cursor.
proc ::ztk::priv::busyoption {name} {
    if {$name ne "-cursor"} {
        return -level 2 -code error -errorcode [list TK LOOKUP OPTION $name] "unknown option \"$name\""
    }
}

proc ::ztk::priv::busyset {w args} {
    variable busy
    if {[llength $args] % 2} {
        return -code error -errorcode {TK VALUE_MISSING} "value for \"[lindex $args end]\" missing"
    }
    foreach {k v} $args {
        ::ztk::priv::busyoption $k
        dict set busy $w $v
    }
    return
}

# `tk fontchooser`: the options are stored, and `show` and `hide` set
# -visible and send <<TkFontchooserVisibility>>. With the font dialog of
# a backend (`::ztk::priv::nativefont`), `show` runs the dialog to its
# end, as the font dialog of Tk on Windows does. A chosen font goes in
# -font and at the end of the words of -command, and the parent gets
# <<TkFontchooserFontChanged>>. With no font dialog, the options are
# only stored.
proc ::ztk::priv::tk_fontshow {} {
    variable fontchooser
    set f $fontchooser(-font)
    if {$f eq "" || [catch {font actual $f} a]} {set a [font actual TkDefaultFont]}
    set size [dict get $a -size]
    # A size below 0 is in pixels.
    if {$size < 0} {set size [expr {round(-$size * 72.0 / [winfo fpixels . 1i])}]}
    set parent $fontchooser(-parent)
    set fontchooser(-visible) 1
    catch {event generate $parent <<TkFontchooserVisibility>>}
    set code [catch {::ztk::priv::nativefont $fontchooser(-title) [dict get $a -family] $size \
        [expr {[dict get $a -weight] eq "bold"}] [expr {[dict get $a -slant] eq "italic"}] \
        [dict get $a -underline] [dict get $a -overstrike] $parent} got opts]
    set fontchooser(-visible) 0
    catch {event generate $parent <<TkFontchooserVisibility>>}
    if {$code} {return -options $opts $got}
    if {$got eq ""} return
    set fontchooser(-font) $got
    if {$fontchooser(-command) ne ""} {uplevel #0 [linsert $fontchooser(-command) end $got]}
    catch {event generate $parent <<TkFontchooserFontChanged>>}
    return
}

proc ::ztk::priv::tk_fontchooser {{sub ""} args} {
    variable fontchooser
    switch -- $sub {
        configure {
            if {[llength $args] == 0} {return [array get fontchooser]}
            if {[llength $args] == 1} {return $fontchooser([lindex $args 0])}
            foreach {k v} $args {
                if {![info exists fontchooser($k)] || $k eq "-visible"} {
                    return -code error -errorcode [list TK LOOKUP OPTION $k] "bad option \"$k\": must be -command, -font, -parent, or -title"
                }
                if {$k eq "-parent"} {::ztk::priv::badwindow $v}
                set fontchooser($k) $v
            }
            return
        }
        show - hide {
            if {$sub eq "show" && [info commands ::ztk::priv::nativefont] ne ""} {
                return [::ztk::priv::tk_fontshow]
            }
            set fontchooser(-visible) [expr {$sub eq "show"}]
            catch {event generate $fontchooser(-parent) <<TkFontchooserVisibility>>}
            return
        }
        default {
            return -code error -errorcode [list TCL LOOKUP SUBCOMMAND $sub] "unknown or ambiguous subcommand \"$sub\": must be configure, hide, or show"
        }
    }
}

# The names of the themes of ttk, and the command that selects one.
proc ::ttk::themes {{all 0}} {
    return [::ttk::style theme names]
}

proc ::ttk::setTheme {theme} {
    ::ttk::style theme use $theme
}

# The bytes of a file, for `image create photo -file`.
proc ::ztk::priv::readbinary {path} {
    set f [open $path rb]
    try {
        return [read $f]
    } finally {
        close $f
    }
}

# Writes bytes to a new file, for `PHOTO write`.
proc ::ztk::priv::writebinary {path data} {
    set f [open $path wb]
    try {
        puts -nonewline $f $data
    } finally {
        close $f
    }
}

# send ?-async? ?-displayof window? ?--? interpName arg ?arg ...?: runs
# a script in the application with that name. The one application that
# ztk reaches is the application of the caller, so the script runs at
# the global level of this interpreter, and each other name gives the
# message of wish for an application that is not on the display. An
# option can have a short form of two or more characters, as in wish.
proc ::send {args} {
    set n [llength $args]
    set i 0
    while {$i < $n} {
        set a [lindex $args $i]
        set len [string length $a]
        if {$a eq "--"} {
            incr i
            break
        } elseif {$len >= 2 && [string equal -length $len $a -async]} {
            incr i
        } elseif {$len >= 2 && [string equal -length $len $a -displayof] && $i + 1 < $n} {
            set w [lindex $args $i+1]
            if {![winfo exists $w]} {
                return -code error -errorcode [list TK LOOKUP WINDOW $w] \
                    "bad window path name \"$w\""
            }
            incr i 2
        } else {
            break
        }
    }
    if {$n - $i < 2} {
        return -code error -errorcode {TCL WRONGARGS} \
            "wrong # args: should be \"send ?-option value ...? interpName arg ?arg ...?\""
    }
    set name [lindex $args $i]
    if {$name ne [tk appname]} {
        return -code error -errorcode [list TK LOOKUP APPLICATION $name] \
            "no application named \"$name\""
    }
    catch {uplevel #0 [concat {*}[lrange $args $i+1 end]]} result opts
    dict incr opts -level
    return -options $opts $result
}

# tk_optionMenu pathName varName value ?value ...?: a menubutton that
# shows the global variable, and a menu with a radio entry for each
# value. Gives the name of the menu.
proc ::tk_optionMenu {w varName first args} {
    upvar #0 $varName var
    if {![info exists var]} {set var $first}
    menubutton $w -textvariable $varName -indicatoron 1 -menu $w.menu \
        -relief raised -anchor c -direction flush
    menu $w.menu -tearoff 0
    foreach v [linsert $args 0 $first] {
        $w.menu add radiobutton -label $v -variable $varName -value $v
    }
    return $w.menu
}

# The folder of the Tk library. ztk has no files of the Tk library, so
# the variable is empty, as an app that only reads it expects.
if {![info exists ::tk_library]} {set ::tk_library ""}

# The order of the keyboard traversal, from the manual page focusNext.n:
# the widgets of a toplevel in depth-first order, the children of a
# widget in their stacking order, with no widget of another toplevel.
# Each command gives the next or the previous widget that can take the
# focus, or the window itself when no other can.
proc ::tk_focusNext {w} {
    set cur $w
    while 1 {
        # The first child that is not a toplevel, else the next sibling of
        # the widget or of an ancestor.
        set next ""
        foreach c [winfo children $cur] {
            if {[winfo toplevel $c] ne $c} {set next $c; break}
        }
        while {$next eq ""} {
            if {[winfo toplevel $cur] eq $cur} {set next $cur; break}
            set parent [winfo parent $cur]
            set sibs [winfo children $parent]
            set i [lsearch -exact $sibs $cur]
            foreach c [lrange $sibs [expr {$i + 1}] end] {
                if {[winfo toplevel $c] ne $c} {set next $c; break}
            }
            if {$next eq ""} {set cur $parent}
        }
        set cur $next
        if {$cur eq $w || [::tk::FocusOK $cur]} {return $cur}
    }
}

proc ::tk_focusPrev {w} {
    set cur $w
    while 1 {
        if {[winfo toplevel $cur] eq $cur} {
            set prev $cur
        } else {
            set parent [winfo parent $cur]
            set sibs [winfo children $parent]
            set i [lsearch -exact $sibs $cur]
            set prev $parent
            for {set k [expr {$i - 1}]} {$k >= 0} {incr k -1} {
                set c [lindex $sibs $k]
                if {[winfo toplevel $c] ne $c} {set prev $c; break}
            }
            if {$prev eq $parent} {
                set cur $prev
                if {$cur eq $w || [::tk::FocusOK $cur]} {return $cur}
                continue
            }
        }
        # The last descendant of the previous sibling, or of the toplevel.
        set cur $prev
        while 1 {
            set last ""
            foreach c [winfo children $cur] {
                if {[winfo toplevel $c] ne $c} {set last $c}
            }
            if {$last eq ""} break
            set cur $last
        }
        if {$cur eq $w || [::tk::FocusOK $cur]} {return $cur}
    }
}

# 1 when the keyboard traversal can stop at a widget: its -takefocus,
# or else a widget that is viewable, not disabled, and takes keys.
proc ::tk::FocusOK {w} {
    if {![catch {$w cget -takefocus} value] && $value ni {"" 0 1}} {
        set value [uplevel #0 $value [list $w]]
        if {$value ne ""} {return [expr {!!$value && [winfo viewable $w]}]}
    }
    return [::ztk::priv::focus_ok $w]
}

if {![info exists ::tcl_interactive]} {set ::tcl_interactive 0}

# The selection command of Tk, inside the app: `own` and `clear` keep the
# owner of each selection, `handle` keeps the handlers, and `get` calls
# the handler of the owner. With no owner, the selection CLIPBOARD gives
# the text of the clipboard.
namespace eval ::ztk::priv::sel {
    variable owner
    variable lost
    variable handler
    array set owner {}
    array set lost {}
    array set handler {}
}

proc ::ztk::priv::sel::Opts {argsVar names} {
    upvar 1 $argsVar a
    set opts [dict create -selection PRIMARY -type STRING -displayof . -format STRING -command {}]
    while {[llength $a] > 1 && [string match -* [lindex $a 0]]} {
        set k [lindex $a 0]
        set full [lsearch -inline -glob $names $k*]
        if {$full eq ""} {
            return -code error "bad option \"$k\": must be [join [lrange $names 0 end-1] {, }], or [lindex $names end]"
        }
        dict set opts $full [lindex $a 1]
        set a [lrange $a 2 end]
    }
    return $opts
}

proc ::selection {sub args} {
    variable ::ztk::priv::sel::owner
    variable ::ztk::priv::sel::lost
    variable ::ztk::priv::sel::handler
    switch -- $sub {
        own {
            set o [::ztk::priv::sel::Opts args {-command -displayof -selection}]
            set s [dict get $o -selection]
            if {[llength $args] == 0} {
                return [expr {[info exists owner($s)] && [winfo exists $owner($s)] ? $owner($s) : ""}]
            }
            set w [lindex $args 0]
            if {[info exists owner($s)] && $owner($s) ne $w && [info exists lost($s)] && $lost($s) ne ""} {
                set cmd $lost($s)
                unset lost($s)
                uplevel #0 $cmd
            }
            set owner($s) $w
            set lost($s) [dict get $o -command]
            return
        }
        clear {
            set o [::ztk::priv::sel::Opts args {-displayof -selection}]
            set s [dict get $o -selection]
            if {[info exists owner($s)]} {
                unset owner($s)
                if {[info exists lost($s)] && $lost($s) ne ""} {
                    set cmd $lost($s)
                    unset lost($s)
                    uplevel #0 $cmd
                }
            }
            return
        }
        handle {
            set o [::ztk::priv::sel::Opts args {-format -selection -type}]
            lassign $args w cmd
            set key [list $w [dict get $o -selection] [dict get $o -type]]
            if {$cmd eq ""} {unset -nocomplain handler($key)} else {set handler($key) $cmd}
            return
        }
        get {
            set o [::ztk::priv::sel::Opts args {-displayof -selection -type}]
            set s [dict get $o -selection]
            set t [dict get $o -type]
            if {[info exists owner($s)] && [winfo exists $owner($s)]} {
                foreach type [list $t UTF8_STRING STRING] {
                    set key [list $owner($s) $s $type]
                    if {![info exists handler($key)]} continue
                    set out ""
                    set offset 0
                    while 1 {
                        set part [uplevel #0 $handler($key) [list $offset 4000]]
                        append out $part
                        if {[string length $part] < 4000} break
                        incr offset 4000
                    }
                    return $out
                }
            }
            if {$s eq "CLIPBOARD"} {return [clipboard get -type $t]}
            return -code error "$s selection doesn't exist or form \"$t\" not defined"
        }
        default {
            return -code error "bad option \"$sub\": must be clear, get, handle, or own"
        }
    }
}

# The grid of `wm grid` for a text or a listbox with -setgrid 1: its size
# in characters and lines and the size of one character and one line. An
# empty list when the widget sets no grid. `wm` calls it for each text
# and listbox of a toplevel, in the order of the tree, until one gives a
# grid.
proc ::ztk::priv::wmgrid {w} {
    if {[catch {$w cget -setgrid} g] || !$g} { return {} }
    set f [$w cget -font]
    return [list [$w cget -width] [$w cget -height] [font measure $f 0] [font metrics $f -linespace]]
}

# tk_setPalette and tk_bisque of palette.n. With one argument, the
# argument is the background, and the other colors come from it: the
# foreground is black on a light background and white on a dark one,
# the active and trough colors are the background 10 percent lighter or
# darker, and the disabled foreground is between the two. Each color
# goes in the option database, and each widget that has the option
# gets it.
proc ::ztk::priv::shade {color pct} {
    lassign [winfo rgb . $color] r g b
    set out "#"
    foreach c [list $r $g $b] {
        set c [expr {$c / 257}]
        if {$pct >= 0} {
            set c [expr {$c + (255 - $c) * $pct / 100}]
        } else {
            set c [expr {$c * (100 + $pct) / 100}]
        }
        append out [format %02x [expr {max(0, min(255, int($c)))}]]
    }
    return $out
}

proc ::tk_setPalette {args} {
    if {[llength $args] == 1} {
        set bg [lindex $args 0]
        set new [list background $bg]
    } elseif {[llength $args] % 2 == 0 && [llength $args] > 0} {
        set new $args
    } else {
        return -code error "wrong # args: should be \"tk_setPalette ?option value ...?\""
    }
    array set p $new
    if {![info exists p(background)]} {
        return -code error "must specify a background color"
    }
    lassign [winfo rgb . $p(background)] r g b
    set light [expr {0.299 * $r + 0.587 * $g + 0.114 * $b > 32768}]
    if {![info exists p(foreground)]} {
        set p(foreground) [expr {$light ? "#000000" : "#ffffff"}]
    }
    set step [expr {$light ? -10 : 10}]
    foreach {name value} [list \
            activeBackground [::ztk::priv::shade $p(background) [expr {-$step}]] \
            activeForeground $p(foreground) \
            highlightBackground $p(background) \
            highlightColor $p(foreground) \
            insertBackground $p(foreground) \
            selectColor [::ztk::priv::shade $p(background) [expr {2 * $step}]] \
            selectBackground [::ztk::priv::shade $p(background) [expr {2 * $step}]] \
            selectForeground $p(foreground) \
            troughColor [::ztk::priv::shade $p(background) $step] \
            disabledForeground [::ztk::priv::shade $p(foreground) [expr {$light ? 60 : -40}]]] {
        if {![info exists p($name)]} {set p($name) $value}
    }
    foreach name [array names p] {
        option add *$name $p($name) widgetDefault
    }
    ::ztk::priv::paletteApply . p
    return
}

proc ::ztk::priv::paletteApply {w pVar} {
    upvar 1 $pVar p
    foreach name [array names p] {
        catch {$w configure -$name $p($name)}
    }
    foreach c [winfo children $w] {
        ::ztk::priv::paletteApply $c p
    }
}

proc ::tk_bisque {} {
    tk_setPalette activeBackground #e6ceb1 activeForeground black \
        background #ffe4c4 disabledForeground #b0b0b0 foreground black \
        highlightBackground #ffe4c4 highlightColor black \
        insertBackground black selectColor #b03060 \
        selectBackground #e6ceb1 selectForeground black \
        troughColor #cdb79e
}
