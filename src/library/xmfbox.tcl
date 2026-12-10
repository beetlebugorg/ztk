# The file dialog in the style of Motif, for tk_getOpenFile and
# tk_getSaveFile when a script sets tk_strictMotif to 1, with the
# commands of Tk that a script or a test can call: tk::MotifFDialog_Create
# and the commands of its parts. src/dialogs.zig evaluates this file
# after dialogs.tcl.
#
# The dialog has a filter entry (a folder and a pattern), the list of the
# folders, the list of the files of the folder that match the pattern,
# and the selection entry with the path of the answer. The state of a
# dialog is the array ::tk::dialog::file::NAME: the widgets (fEnt, dList,
# fList, sEnt), the folder (selectPath), the pattern (filter), and the
# file (selectFile). A name that starts with ~ is a file name, never the
# home folder of a user, so the paths are joined as text with "/".
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::tk::dialog::file {}

# Joins a folder and a name as text, so a name such as ~x stays a name.
# A path from the root, also with the drive of Windows. A name with ~
# stays a name.
proc ::tk::MotifFDialog_Absolute {path} {
    return [expr {[string index $path 0] eq "/" || [regexp {^[A-Za-z]:/} $path]}]
}

proc ::tk::MotifFDialog_Join {dir name} {
    if {$name eq ""} { return $dir }
    return [expr {[string index $dir end] eq "/" ? "$dir$name" : "$dir/$name"}]
}

# Splits a path at its last "/": the folder and the name.
proc ::tk::MotifFDialog_Split {path} {
    set i [string last / $path]
    if {$i < 0} { return [list "" $path] }
    set dir [string range $path 0 [expr {$i - 1}]]
    if {$dir eq ""} { set dir / }
    return [list $dir [string range $path [expr {$i + 1}] end]]
}

# tk_getOpenFile and tk_getSaveFile in the style of Motif.
proc ::tk::MotifFDialog {type args} {
    set dataName __tk_filedialog
    upvar #0 ::tk::dialog::file::$dataName data
    set w [MotifFDialog_Create $dataName $type $args]
    # The end of the wait destroys the dialog, and with it its array, so
    # the type variable and the filters are read before.
    set typevar $data(-typevariable)
    set filters $data(filters)
    set r [::ztk::dialog::Wait $w $data(sEnt)]
    if {$r ne "" && $typevar ne "" && [llength $filters]} {
        upvar #0 $typevar tv
        set tv [lindex [dict keys $filters] 0]
    }
    return $r
}

# Makes the dialog, or sets up the one that exists, and fills its lists.
# Gives the path of its toplevel: the dataName under the parent.
proc ::tk::MotifFDialog_Create {dataName type argList} {
    upvar #0 ::tk::dialog::file::$dataName data
    # The options in the order of the message of a bad option of Tk.
    if {$type eq "open"} {
        set defaults [list -defaultextension "" -filetypes "" -initialdir "" -initialfile "" -multiple 0 -parent . -title "" -typevariable ""]
    } else {
        set defaults [list -confirmoverwrite 1 -defaultextension "" -filetypes "" -initialdir "" -initialfile "" -parent . -title "" -typevariable ""]
    }
    set opts [::ztk::dialog::Options $defaults $argList]
    foreach {k v} $opts { set data($k) $v }
    set data(type) $type
    set data(filters) [::ztk::dialog::Filters $data(-filetypes)]
    if {$data(-title) eq ""} {
        set data(-title) [::ztk::dialog::Mc [expr {$type eq "open" ? "Open" : "Save As"}]]
    }
    set parent $data(-parent)
    set w [expr {$parent eq "." ? ".$dataName" : "$parent.$dataName"}]
    if {![winfo exists $w] || [winfo class $w] ne "TkMotifFDialog"} {
        catch {destroy $w}
        MotifFDialog_Build $w $dataName
    }
    wm title $w $data(-title)
    $data(fList) configure -selectmode [expr {$type eq "open" && $data(-multiple) ? "extended" : "browse"}]
    set dir $data(-initialdir)
    if {$dir eq "" || ![file isdirectory $dir]} { set dir [pwd] }
    set data(selectPath) [file normalize $dir]
    set data(selectFile) $data(-initialfile)
    set data(filter) *
    if {[llength $data(filters)]} { set data(filter) [lindex [dict values $data(filters)] 0 0] }
    MotifFDialog_Update $w
    return $w
}

proc ::tk::MotifFDialog_Build {w dataName} {
    upvar #0 ::tk::dialog::file::$dataName data
    toplevel $w -class TkMotifFDialog
    set data(w) $w
    set data(dataName) $dataName
    label $w.fl -text [::ztk::dialog::Mc "Filter"] -anchor w
    entry $w.fe
    frame $w.lists
    foreach {f text} {d Directory f Files} {
        frame $w.lists.$f
        label $w.lists.$f.l -text [::ztk::dialog::Mc $text] -anchor w
        listbox $w.lists.$f.b -width 24 -height 10 -exportselection 0 -yscrollcommand [list $w.lists.$f.s set]
        scrollbar $w.lists.$f.s -command [list $w.lists.$f.b yview]
        pack $w.lists.$f.l -side top -fill x
        pack $w.lists.$f.s -side right -fill y
        pack $w.lists.$f.b -side left -fill both -expand 1
        pack $w.lists.$f -side left -fill both -expand 1 -padx 4
    }
    label $w.sl -text [::ztk::dialog::Mc "Selection"] -anchor w
    entry $w.se
    frame $w.bot
    button $w.bot.ok -text [::ztk::dialog::Mc OK] -command [list ::tk::MotifFDialog_OkCmd $w]
    button $w.bot.filter -text [::ztk::dialog::Mc Filter] -command [list ::tk::MotifFDialog_FilterCmd $w]
    button $w.bot.cancel -text [::ztk::dialog::Mc Cancel] -command [list set ::ztk::dialog::answer ""]
    pack $w.bot.ok $w.bot.filter $w.bot.cancel -side left -expand 1 -padx 6
    pack $w.bot -side bottom -fill x -pady 8
    pack $w.se -side bottom -fill x -padx 8
    pack $w.sl -side bottom -fill x -padx 8
    pack $w.fl -side top -fill x -padx 8 -pady {8 0}
    pack $w.fe -side top -fill x -padx 8
    pack $w.lists -side top -fill both -expand 1 -padx 4 -pady 6
    # __cancel is the button of Escape and of the close of the window.
    button $w.__cancel -command [list set ::ztk::dialog::answer ""]
    wm protocol $w WM_DELETE_WINDOW [list $w.__cancel invoke]
    set data(fEnt) $w.fe
    set data(dList) $w.lists.d.b
    set data(fList) $w.lists.f.b
    set data(sEnt) $w.se
    set data(okBtn) $w.bot.ok
    set data(filterBtn) $w.bot.filter
    set data(cancelBtn) $w.bot.cancel
    bind $w <Key-Escape> [list $w.__cancel invoke]
    bind $data(fEnt) <Key-Return> [list ::tk::MotifFDialog_ActivateFEnt $w]
    bind $data(sEnt) <Key-Return> [list ::tk::MotifFDialog_ActivateSEnt $w]
    bind $data(dList) <<ListboxSelect>> [list ::tk::MotifFDialog_BrowseDList $w]
    bind $data(dList) <Double-Button-1> [list ::tk::MotifFDialog_ActivateDList $w]
    bind $data(dList) <Key-Return> [list ::tk::MotifFDialog_ActivateDList $w]
    bind $data(fList) <<ListboxSelect>> [list ::tk::MotifFDialog_BrowseFList $w]
    bind $data(fList) <Double-Button-1> [list ::tk::MotifFDialog_ActivateFList $w]
    bind $data(fList) <Key-Return> [list ::tk::MotifFDialog_ActivateFList $w]
    bind $w <Destroy> [list ::tk::MotifFDialog_Gone %W $w $dataName]
}

proc ::tk::MotifFDialog_Gone {path w dataName} {
    if {$path eq $w} { catch {unset ::tk::dialog::file::$dataName} }
}

proc ::tk::MotifFDialog_Data {w} {
    return ::tk::dialog::file::[winfo name $w]
}

# The folder and the pattern of the filter entry. A relative entry is
# under the folder of the dialog. A folder gives the pattern *; else the
# name after the last "/" is the pattern, with ./ before a name that
# starts with ~. A folder that does not exist keeps the old filter.
proc ::tk::MotifFDialog_InterpFilter {w} {
    upvar #0 [MotifFDialog_Data $w] data
    set text [string trim [$data(fEnt) get]]
    if {$text eq ""} { return [list $data(selectPath) *] }
    if {![MotifFDialog_Absolute $text]} { set text [MotifFDialog_Join $data(selectPath) $text] }
    if {[file isdirectory $text]} {
        if {$text ne "/"} { set text [string trimright $text /] }
        return [list $text *]
    }
    lassign [MotifFDialog_Split $text] dir pat
    if {![file isdirectory $dir]} {
        bell
        return [list $data(selectPath) $data(filter)]
    }
    if {[string index $pat 0] eq "~"} { set pat ./$pat }
    if {$pat eq ""} { set pat * }
    return [list $dir $pat]
}

# Fills the lists from the folder and the pattern, and the two entries.
proc ::tk::MotifFDialog_Update {w} {
    upvar #0 [MotifFDialog_Data $w] data
    $data(fEnt) delete 0 end
    $data(fEnt) insert 0 [MotifFDialog_Join $data(selectPath) $data(filter)]
    $data(sEnt) delete 0 end
    $data(sEnt) insert 0 [MotifFDialog_Join $data(selectPath) $data(selectFile)]
    MotifFDialog_LoadFiles $w
}

proc ::tk::MotifFDialog_LoadFiles {w} {
    upvar #0 [MotifFDialog_Data $w] data
    $data(dList) delete 0 end
    $data(fList) delete 0 end
    set dir $data(selectPath)
    $data(dList) insert end ..
    foreach d [lsort -dictionary [glob -nocomplain -tails -types d -directory $dir *]] {
        $data(dList) insert end [MotifFDialog_Bare $d]
    }
    set pat $data(filter)
    if {[string range $pat 0 1] eq "./"} { set pat [string range $pat 2 end] }
    set files {}
    foreach p [split $pat " "] {
        if {$p eq ""} { continue }
        foreach f [glob -nocomplain -tails -types f -directory $dir -- $p] { lappend files [MotifFDialog_Bare $f] }
    }
    foreach f [lsort -unique $files] { $data(fList) insert end $f }
}

# A name of glob with no ./ before it.
proc ::tk::MotifFDialog_Bare {name} {
    return [expr {[string range $name 0 1] eq "./" ? [string range $name 2 end] : $name}]
}

# A click in the folders: the filter entry shows that folder.
proc ::tk::MotifFDialog_BrowseDList {w} {
    upvar #0 [MotifFDialog_Data $w] data
    set i [$data(dList) curselection]
    if {[llength $i] != 1} { return }
    set dir [MotifFDialog_Sub $data(selectPath) [$data(dList) get $i]]
    $data(fEnt) delete 0 end
    $data(fEnt) insert 0 [MotifFDialog_Join $dir $data(filter)]
}

proc ::tk::MotifFDialog_Sub {dir name} {
    if {$name eq ".."} { return [lindex [MotifFDialog_Split $dir] 0] }
    return [MotifFDialog_Join $dir $name]
}

# A double click in the folders: the dialog goes into that folder.
proc ::tk::MotifFDialog_ActivateDList {w} {
    upvar #0 [MotifFDialog_Data $w] data
    set i [$data(dList) curselection]
    if {[llength $i] != 1} { return }
    set data(selectPath) [MotifFDialog_Sub $data(selectPath) [$data(dList) get $i]]
    set data(selectFile) ""
    MotifFDialog_Update $w
}

# A click in the files: the selection entry shows the path of the file,
# or the paths of the files with -multiple.
proc ::tk::MotifFDialog_BrowseFList {w} {
    upvar #0 [MotifFDialog_Data $w] data
    set names {}
    foreach i [$data(fList) curselection] { lappend names [$data(fList) get $i] }
    if {![llength $names]} { return }
    $data(sEnt) delete 0 end
    if {[llength $names] == 1} {
        set data(selectFile) [lindex $names 0]
        $data(sEnt) insert 0 [MotifFDialog_Join $data(selectPath) $data(selectFile)]
    } else {
        set data(selectFile) $names
        $data(sEnt) insert 0 [lmap n $names { MotifFDialog_Join $data(selectPath) $n }]
    }
    $data(sEnt) xview end
}

proc ::tk::MotifFDialog_ActivateFList {w} {
    MotifFDialog_BrowseFList $w
    MotifFDialog_ActivateSEnt $w
}

proc ::tk::MotifFDialog_ActivateFEnt {w} {
    upvar #0 [MotifFDialog_Data $w] data
    lassign [MotifFDialog_InterpFilter $w] data(selectPath) data(filter)
    MotifFDialog_Update $w
}

proc ::tk::MotifFDialog_FilterCmd {w} { MotifFDialog_ActivateFEnt $w }
proc ::tk::MotifFDialog_OkCmd {w} { MotifFDialog_ActivateSEnt $w }

# The answer from the selection entry. A folder opens in the dialog. An
# open needs a file that exists; a save adds the default extension and
# asks before it replaces a file. The answer goes to tk::Priv.
proc ::tk::MotifFDialog_ActivateSEnt {w} {
    upvar #0 [MotifFDialog_Data $w] data
    variable Priv
    set text [string trim [$data(sEnt) get]]
    if {$text eq ""} { return }
    if {$data(type) eq "open" && $data(-multiple) && [llength $data(selectFile)] > 1} {
        set paths [lmap n $data(selectFile) { MotifFDialog_Join $data(selectPath) $n }]
        set Priv(selectFilePath) $paths
        set Priv(selectFile) $data(selectFile)
        set Priv(selectPath) $data(selectPath)
        set ::ztk::dialog::answer $paths
        return
    }
    if {![MotifFDialog_Absolute $text]} { set text [MotifFDialog_Join $data(selectPath) $text] }
    if {[file isdirectory $text]} {
        set data(selectPath) [expr {$text eq "/" ? "/" : [string trimright $text /]}]
        set data(selectFile) ""
        MotifFDialog_Update $w
        return
    }
    lassign [MotifFDialog_Split $text] dir name
    if {![file isdirectory $dir]} {
        tk_messageBox -parent $w -icon warning -type ok -message "The folder \"$dir\" does not exist."
        return
    }
    if {$data(type) eq "open"} {
        if {![file exists $text]} {
            tk_messageBox -parent $w -icon warning -type ok -message "The file \"$text\" does not exist."
            return
        }
    } else {
        set ext $data(-defaultextension)
        if {$ext ne "" && [file extension $name] eq ""} {
            if {[string index $ext 0] ne "."} { set ext .$ext }
            append name $ext
            set text [MotifFDialog_Join $dir $name]
        }
        if {[file exists $text] && $data(-confirmoverwrite)} {
            set keep $::ztk::dialog::answer
            set r [tk_messageBox -parent $w -icon warning -type yesno -default no \
                -message "[::ztk::dialog::Mc {File}] \"$text\" [::ztk::dialog::Mc {already exists.}]" \
                -detail [::ztk::dialog::Mc "Do you want to replace it?"]]
            set ::ztk::dialog::answer $keep
            if {$r ne "yes"} { return }
        }
    }
    set data(selectPath) $dir
    set data(selectFile) $name
    set Priv(selectFilePath) $text
    set Priv(selectFile) $name
    set Priv(selectPath) $dir
    set ::ztk::dialog::answer $text
}
