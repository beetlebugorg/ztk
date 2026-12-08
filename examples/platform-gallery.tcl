# A gallery of the widgets of ztk for each platform: buttons, an entry,
# check and radio buttons, a listbox with a scrollbar, a notebook with a
# treeview and a canvas, a combobox, a menubutton, a scale, a
# progressbar, and a text widget. The pictures of the platform pages show
# it. On a phone the widgets stay inside the insets of the screen. In a
# window that is narrow and tall, such as a phone in portrait, the two
# groups of widgets are one column. In landscape, on a tablet, and on a
# desktop they are side by side. A desktop window also gets a menu bar.
# It runs in ztk and in wish 8.6.
#
#   ztk examples/platform-gallery.tcl
#   ztk --ios examples/platform-gallery.tcl
#   ztk --android examples/platform-gallery.tcl
#
# Words of the form KEY=VALUE choose the state of the screen for a
# picture:
#   tab=general|tree|canvas|about   the tab of the notebook (default general)
#   menu=1                          open the menu of the menubutton
#   combo=1                         open the list of the combobox
#   focus=entry                     put the keyboard focus in the entry
#   focus=text                      put the keyboard focus in the text
#   size=WxH                        the size of the window on a desktop
#                                   (default 760x460)
# The words come from three places, and a later word wins:
#   1. the arguments of the script:
#      ztk examples/platform-gallery.tcl tab=tree
#   2. the environment variable ZTK_GALLERY, when the script has env:
#      ZTK_GALLERY="tab=tree" ztk --allow env examples/platform-gallery.tcl
#   3. the file gallery.state next to the script, or in the folder of
#      tk appdata. A phone app reads no argument, so give it the file:
#      ztk --ios examples/platform-gallery.tcl examples/gallery.state

set state [dict create tab general menu 0 combo 0 focus "" size ""]
set words $argv
catch {lappend words {*}$::env(ZTK_GALLERY)}
set dirs {}
catch {lappend dirs [file dirname [info script]]}
catch {lappend dirs [tk appdata]}
foreach dir $dirs {
    if {$dir eq ""} continue
    if {[catch {
        set file [file join $dir gallery.state]
        if {[file exists $file]} {
            set f [open $file]
            lappend words {*}[read $f]
            close $f
            break
        }
    }]} {
        # A sandbox with no file command reads only the arguments.
        break
    }
}
foreach word $words {
    if {[regexp {^(tab|menu|combo|focus|size)=(.*)$} $word -> key value]} {
        dict set state $key $value
    }
}

set phone 0
catch {set phone [tk touchscreen]}
wm title . "Widget gallery"
if {!$phone} {
    set size [dict get $state size]
    if {$size eq ""} {set size 760x460}
    wm geometry . $size
}

# The menu bar of a desktop. macOS shows it at the top of the screen, and
# the other systems in the window. An accelerator names the key of the
# platform: Command on macOS, and Ctrl on the others.
if {!$phone} {
    # `tk windowingsystem` gives aqua on macOS; ztk::has mac also holds
    # in a build for macOS that runs with another --windowingsystem.
    set mac [expr {[tk windowingsystem] eq "aqua" || (![catch {ztk::has mac} m] && $m)}]
    set mod [expr {$mac ? "Command" : "Ctrl"}]
    set key [expr {$mac ? "Command" : "Control"}]
    menu .bar
    . configure -menu .bar
    foreach {name text} {file File edit Edit view View help Help} {
        menu .bar.$name -tearoff 0
        .bar add cascade -label $text -menu .bar.$name -underline 0
    }
    .bar.file add command -label "New" -accelerator $mod+N -command {set status "New."}
    .bar.file add command -label "Open..." -accelerator $mod+O -command {set status "Open."}
    .bar.file add separator
    .bar.file add command -label "Quit" -accelerator $mod+Q -command exit
    .bar.edit add command -label "Undo" -accelerator $mod+Z -command {set status "Undo."}
    .bar.edit add separator
    .bar.edit add command -label "Copy" -accelerator $mod+C
    .bar.edit add command -label "Paste" -accelerator $mod+V
    .bar.view add checkbutton -label "Show grid" -variable grid
    .bar.view add separator
    .bar.view add radiobutton -label "Small" -variable zoom -value small
    .bar.view add radiobutton -label "Large" -variable zoom -value large
    .bar.help add command -label "About the gallery" -command {set status "A gallery of ztk."}
    set grid 1
    set zoom small
    bind . <$key-n> {set status "New."}
    bind . <$key-o> {set status "Open."}
}

ttk::frame .main -padding 12
ttk::label .main.title -text "Widget gallery" -font TkHeadingFont
ttk::frame .main.a
ttk::frame .main.b
grid .main.title -row 0 -column 0 -columnspan 2 -sticky w -pady {0 8}
grid columnconfigure .main {0 1} -weight 1 -uniform col
pack .main -fill both -expand 1

# Buttons and an entry. A tap on the entry opens the soft keyboard, and
# Return closes it.
set a .main.a
ttk::frame $a.buttons
ttk::button $a.buttons.save -text "Save" -default active -command {set status "Saved."}
ttk::button $a.buttons.cancel -text "Cancel" -command {set status "Canceled."}
pack $a.buttons.save $a.buttons.cancel -side left -padx {0 8}
ttk::entry $a.name -textvariable name
set name "Ada Lovelace"
bind $a.name <Return> {focus .}

# Check and radio buttons.
ttk::frame $a.checks
ttk::checkbutton $a.checks.wifi -text "Wi-Fi" -variable wifi
ttk::checkbutton $a.checks.sync -text "Sync" -variable sync
set wifi 1
set sync 0
pack $a.checks.wifi $a.checks.sync -side left -padx {0 16}
ttk::frame $a.radios
foreach {v t} {s Small m Medium l Large} {
    ttk::radiobutton $a.radios.$v -text $t -variable size -value $v
    pack $a.radios.$v -side left -padx {0 16}
}
set size m

# A listbox with a scrollbar.
ttk::frame $a.files
# A row of a list is 44 high on a touch screen, so a phone shows fewer.
set rows [expr {$phone ? 2 : 4}]
listbox $a.files.list -height $rows -exportselection 0 \
    -yscrollcommand [list $a.files.sb set]
ttk::scrollbar $a.files.sb -orient vertical -command [list $a.files.list yview]
$a.files.list insert end Apples Pears Plums Cherries Figs Grapes Lemons Limes
$a.files.list selection set 1
pack $a.files.sb -side right -fill y
pack $a.files.list -side left -fill both -expand 1

ttk::label $a.status -textvariable status
set status "Tap a widget."
if {!$phone} {set status "Click a widget."}
foreach w {buttons name checks radios files status} {
    pack $a.$w -fill x -pady 6
}

# A notebook with a treeview and a canvas, a combobox and a menubutton, a
# scale with a progressbar, and a text widget.
set b .main.b
ttk::notebook $b.tabs
ttk::frame $b.tabs.general -padding 10
ttk::label $b.tabs.general.l -text "Settings of the app"
ttk::checkbutton $b.tabs.general.auto -text "Save on exit" -variable autosave
set autosave 1
pack $b.tabs.general.l $b.tabs.general.auto -anchor w -pady {0 6}
$b.tabs add $b.tabs.general -text General

ttk::frame $b.tabs.tree -padding 4
ttk::treeview $b.tabs.tree.t -columns size -height $rows \
    -yscrollcommand [list $b.tabs.tree.sb set]
ttk::scrollbar $b.tabs.tree.sb -orient vertical -command [list $b.tabs.tree.t yview]
$b.tabs.tree.t heading #0 -text Name
$b.tabs.tree.t heading size -text Size
$b.tabs.tree.t column size -width 70 -anchor e
$b.tabs.tree.t column #0 -width 120
foreach {folder files} {
    Documents {{report.pdf "1.2 MB"} {notes.txt "4 KB"}}
    Pictures {{photo.png "3.4 MB"} {map.svg "88 KB"}}
} {
    set id [$b.tabs.tree.t insert {} end -text $folder -open 1]
    foreach file $files {
        $b.tabs.tree.t insert $id end -text [lindex $file 0] -values [list [lindex $file 1]]
    }
}
$b.tabs.tree.t selection set [lindex [$b.tabs.tree.t children [lindex [$b.tabs.tree.t children {}] 0]] 0]
pack $b.tabs.tree.sb -side right -fill y
pack $b.tabs.tree.t -side left -fill both -expand 1
$b.tabs add $b.tabs.tree -text Tree

# The canvas takes the colors of the text widget, which follow the theme.
ttk::frame $b.tabs.canvas -padding 4
canvas $b.tabs.canvas.c -height 120 -width 200 -highlightthickness 0
pack $b.tabs.canvas.c -fill both -expand 1
$b.tabs add $b.tabs.canvas -text Canvas
proc draw {c w h} {
    $c delete all
    set values {40 75 55 90 65}
    set colors {#4c7bd9 #e0803a #4caf6a #c04c8c #3aa6c0}
    set pad 10
    set n [llength $values]
    set bw [expr {($w - 2 * $pad) / double($n)}]
    set base [expr {$h - $pad}]
    for {set i 0} {$i < $n} {incr i} {
        set x0 [expr {$pad + $i * $bw + 4}]
        set x1 [expr {$pad + ($i + 1) * $bw - 4}]
        set y0 [expr {$base - ($base - $pad) * [lindex $values $i] / 100.0}]
        $c create rectangle $x0 $y0 $x1 $base -fill [lindex $colors $i] -outline ""
    }
    $c create line $pad $base [expr {$w - $pad}] $base -fill #808080 -width 2
}
bind $b.tabs.canvas.c <Configure> {draw %W %w %h}

ttk::frame $b.tabs.about -padding 10
ttk::label $b.tabs.about.l -text "One script on each platform"
pack $b.tabs.about.l -anchor w
$b.tabs add $b.tabs.about -text About

ttk::frame $b.pick
ttk::combobox $b.pick.color -textvariable color -state readonly -width 8 \
    -values {Red Green Blue Orange}
set color Blue
ttk::menubutton $b.pick.fruit -text "Fruit: Plums" -menu $b.pick.fruit.m
menu $b.pick.fruit.m -tearoff 0
foreach f {Apples Pears Plums Cherries} {
    $b.pick.fruit.m add command -label $f -command [list $b.pick.fruit configure -text "Fruit: $f"]
}
pack $b.pick.color -side left -padx {0 8}
pack $b.pick.fruit -side left

ttk::frame $b.level
ttk::scale $b.level.scale -from 0 -to 100 -variable level
ttk::progressbar $b.level.bar -maximum 100 -variable level
set level 60
pack $b.level.scale $b.level.bar -fill x -pady 4

text $b.notes -height [expr {$phone ? 2 : 3}] -width 20 -wrap word
$b.notes insert end "A text widget. Select this text, or type a note."
$b.tabs.canvas.c configure -background [$b.notes cget -background]
foreach w {tabs pick level notes} {
    pack $b.$w -fill x -pady 6
}

# One column in a narrow, tall window, such as a phone in portrait. Two
# columns in landscape, on a tablet, and on a desktop.
proc layout {} {
    set w [winfo width .]
    if {$w > [winfo height .] || $w >= 600} {
        grid .main.a -row 1 -column 0 -columnspan 1 -sticky new -padx {0 16}
        grid .main.b -row 1 -column 1 -columnspan 1 -sticky new -padx 0
    } else {
        grid .main.a -row 1 -column 0 -columnspan 2 -sticky new -padx 0
        grid .main.b -row 2 -column 0 -columnspan 2 -sticky new -padx 0
    }
}

# Keep the widgets inside the insets. A desktop has no insets. The
# keyboard needs no room here: ztk moves the widgets up to show the
# widget that has the focus.
proc insets {} {
    if {[catch {tk insets .} i]} return
    pack configure .main -padx [list [dict get $i left] [dict get $i right]] \
        -pady [list [dict get $i top] [dict get $i bottom]]
}
bind . <Configure> {if {"%W" eq "."} layout}
bind . <<Insets>> insets
layout
insets

# The state of the screen.
set tab [dict get $state tab]
if {$tab in {general tree canvas about}} {
    $b.tabs select $b.tabs.$tab
}
if {[dict get $state focus] eq "entry"} {
    focus $a.name
    $a.name icursor end
} elseif {[dict get $state focus] eq "text"} {
    focus $b.notes
    $b.notes mark set insert end
}
foreach {key target} [list menu $b.pick.fruit combo $b.pick.color] {
    if {[dict get $state $key] ne "1" || ![llength [info commands ::ztk::inject]]} continue
    # Click the menubutton or the combobox through the hit test, as a
    # pointer does.
    update
    update
    set mb $target
    set x [expr {[winfo rootx $mb] - [winfo rootx .] + [winfo width $mb] / 2}]
    set y [expr {[winfo rooty $mb] - [winfo rooty .] + [winfo height $mb] / 2}]
    ztk::inject . motion $x $y
    ztk::inject . press 1 $x $y
    ztk::inject . release 1 $x $y
}
