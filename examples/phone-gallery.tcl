# A gallery of the widgets of ztk for a phone or a tablet: buttons, an
# entry, check and radio buttons, a listbox, a notebook, a menubutton, a
# scale, a progressbar, and a text widget. The widgets stay inside the
# insets of the screen. On a phone in portrait the two groups of
# widgets are one column, and in landscape or on a tablet they are side
# by side. It also runs on a desktop. The pictures of docs/ios.md and docs/android.md show it.
#
#   ztk --ios examples/phone-gallery.tcl
#   ztk bundle -o Gallery.apk --target aarch64-linux-android examples/phone-gallery.tcl
wm title . "Widget gallery"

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
ttk::button $a.buttons.save -text "Save" -command {set status "Saved."}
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

# A listbox.
listbox $a.list -height 4 -exportselection 0
$a.list insert end Apples Pears Plums Cherries Figs
$a.list selection set 1

ttk::label $a.status -textvariable status
set status "Tap a widget."
foreach w {buttons name checks radios list status} {
    pack $a.$w -fill x -pady 6
}

# A notebook, a menubutton, a scale with a progressbar, and a text widget.
set b .main.b
ttk::notebook $b.tabs
foreach {tab text} {general "Settings of the app" about "ztk on a phone"} {
    ttk::frame $b.tabs.$tab -padding 10
    ttk::label $b.tabs.$tab.l -text $text
    pack $b.tabs.$tab.l -anchor w
    $b.tabs add $b.tabs.$tab -text [string totitle $tab]
}

ttk::menubutton $b.fruit -text "Fruit: Plums" -menu $b.fruit.m
menu $b.fruit.m -tearoff 0
foreach f {Apples Pears Plums Cherries} {
    $b.fruit.m add command -label $f -command [list $b.fruit configure -text "Fruit: $f"]
}

ttk::frame $b.level
ttk::scale $b.level.scale -from 0 -to 100 -variable level
ttk::progressbar $b.level.bar -maximum 100 -variable level
set level 60
pack $b.level.scale $b.level.bar -fill x -pady 4

text $b.notes -height 3 -wrap word
$b.notes insert end "A text widget. Tap it and type a note."
foreach w {tabs fruit level notes} {
    pack $b.$w -fill x -pady 6
}

# One column on a phone in portrait, two columns in landscape and on a
# tablet.
proc layout {} {
    set w [winfo width .]
    if {$w > [winfo height .] || $w >= 700} {
        grid .main.a -row 1 -column 0 -columnspan 1 -sticky new -padx {0 16}
        grid .main.b -row 1 -column 1 -columnspan 1 -sticky new -padx 0
    } else {
        grid .main.a -row 1 -column 0 -columnspan 2 -sticky new -padx 0
        grid .main.b -row 2 -column 0 -columnspan 2 -sticky new -padx 0
    }
}

# Keep the widgets inside the insets and above the keyboard.
proc insets {} {
    set i [tk insets .]
    set bottom [expr {max([dict get $i bottom], [dict get $i keyboard])}]
    pack configure .main -padx [list [dict get $i left] [dict get $i right]] \
        -pady [list [dict get $i top] $bottom]
}
bind . <Configure> {if {"%W" eq "."} layout}
bind . <<Insets>> insets
layout
insets
