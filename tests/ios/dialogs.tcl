# The test app of tests/ios-dialogs.sh: the native dialogs of
# tk_messageBox and tk_chooseColor (src/platform/ios/dialogs.zig). The
# answer of each dialog comes from ZTK_TEST_MODAL, which the script runs
# with three values; the app writes each result, then "dialogs: done".
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

ttk::label .l -text "Dialogs"
pack .l -padx 20 -pady 60
after 500 {
    puts "dialogs: native [expr {[info commands ::ztk::priv::nativemessagebox] ne ""}] [expr {[info commands ::ztk::priv::nativecolor] ne ""}]"
    puts "dialogs: yesno [tk_messageBox -type yesno -message "Delete the list?" -detail "It leaves this phone." -default no]"
    puts "dialogs: okcancel [tk_messageBox -type okcancel -message "Send the note?"]"
    puts "dialogs: abortretryignore [tk_messageBox -type abortretryignore -icon error -message "The disk is full."]"
    puts "dialogs: color [tk_chooseColor -initialcolor #3b82f6 -title "Pen color"]"
    # tk_getOpenFile is the document picker; save and folder stay the
    # dialogs that ztk draws, procs of library/dialogs.tcl.
    puts "dialogs: kinds [expr {[info procs tk_getOpenFile] eq ""}] [expr {[info procs tk_getSaveFile] ne ""}] [expr {[info procs tk_chooseDirectory] ne ""}]"
    foreach {name text} {pick-me.txt "a list" note.md "# Note"} {
        set ch [open /$name w]; puts -nonewline $ch $text; close $ch
    }
    set f [tk_getOpenFile -filetypes {{Text .txt} {Markdown .md}}]
    if {$f eq ""} {
        puts "dialogs: open none"
    } else {
        set ch [open $f]; set text [read $ch]; close $ch
        puts "dialogs: open [string match /ztk-files/*/pick-me.txt $f] $text"
    }
    set l [tk_getOpenFile -multiple 1]
    puts "dialogs: multiple [llength $l] [lmap x $l {file tail $x}]"
    # The window gets events again after the dialogs.
    event generate .l <<Probe>>
    bind .l <<Probe>> {puts "dialogs: event fired"}
    event generate .l <<Probe>>
    update
    puts "dialogs: done"
}
