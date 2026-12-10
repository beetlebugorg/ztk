# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A notepad: open a text file, edit it, and save it. On the desktop it
# uses the file dialogs of the system. On the web (ztk bundle --target
# web --allow file,channels -o Notepad.zip --serve main.tcl) it uses the
# dialogs of the browser: an open reads the picked file, and a save
# writes the file of the save dialog, or a download where the browser
# has no such dialog.
wm title . "Notepad"
set ::types {{"Text files" {.txt .md .tcl}} {"All files" *}}
set ::current ""

frame .bar
button .bar.open -text "Open…" -command openFile
button .bar.save -text "Save As…" -command saveFile
label .bar.name -text "No file"
pack .bar.open .bar.save -side left -padx 4 -pady 4
pack .bar.name -side left -padx 8
pack .bar -fill x
text .t -width 60 -height 18 -wrap word
pack .t -fill both -expand 1 -padx 4 -pady 4
.t insert end "Open a text file, or type here, then save it."

proc openFile {} {
    set path [tk_getOpenFile -title "Open a text file" -filetypes $::types]
    if {$path eq ""} return
    set f [open $path]
    set text [read $f]
    close $f
    .t delete 1.0 end
    .t insert end $text
    set ::current [file tail $path]
    .bar.name configure -text $::current
}

proc saveFile {} {
    set name [expr {$::current eq "" ? "notes.txt" : $::current}]
    set path [tk_getSaveFile -title "Save the text" -initialfile $name -defaultextension .txt -filetypes $::types]
    if {$path eq ""} return
    set f [open $path w]
    puts -nonewline $f [.t get 1.0 "end - 1 chars"]
    close $f
    set ::current [file tail $path]
    .bar.name configure -text "Saved $::current"
}
