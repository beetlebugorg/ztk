# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Tests the file dialog that ztk draws (src/library/dialogs.tcl): the
# order of the list, the sort, the hidden files, the completion of a
# name, the keys, the path bar, the names for a screen reader, and the
# answers. tests/file-dialog.sh runs it headless with the capability file.
set fails 0
proc check {name got want} {
    if {$got ne $want} {
        puts stderr "FAIL: $name\n  got:  $got\n  want: $want"
        incr ::fails
    } else {
        puts stderr "ok: $name"
    }
}
set dir [file normalize [lindex $argv 0]]
file mkdir $dir/src $dir/Archive
foreach {f n} {notes.txt 2400 report.pdf 120000 a.txt 10 .secret.txt 1} {
    set c [open $dir/$f w]; puts -nonewline $c [string repeat x $n]; close $c
}
set t .__tk_filedialog.main.list.t
proc names {} { lmap id [$::t children {}] { $::t item $id -text } }
proc key {w k} { focus -force $w; event generate $w <Key-$k> }

# Runs a dialog; the script runs while it waits, then the dialog gets
# its answer from the script or a Cancel.
proc run {script cmd} {
    after 0 [list apply [list {} [string map [list @S@ $script] {
        if {[catch {@S@} e]} { check "no error in the script" $e "" }
        if {$::ztk::dialog::answer eq "\0"} { set ::ztk::dialog::answer "" }
    }]]]
    return [{*}$cmd]
}

run {
    check "folders first, then the files of the filter" [names] {Archive src a.txt notes.txt}
    check "the count" $::ztk::dialog::fd(count) "2 folders, 2 files"
    check "the program has files in it, and they are no place" \
        [list [llength [lsearch -all -glob [file volumes] //zipfs:*]] [lsearch -glob [::ztk::dialog::FilePlaces] //zipfs:*]] {1 -1}
    check "the size" [$::t set [lindex [$::t children {}] 3] size] "2.4 kB"
    check "the time of the change" [string match "????-??-?? ??:??*" [$::t set [lindex [$::t children {}] 3] modified]] 1
    check "the name for a screen reader" [tk accessible get_acc_name $::t] "Files in [file tail $::dir]"
    ::ztk::dialog::FileSort .__tk_filedialog size
    ::ztk::dialog::FileSort .__tk_filedialog size
    check "the sort by size, turned" [names] {src Archive notes.txt a.txt}
    check "the heading shows the order" [$::t heading size -text] "Size ↓"
    ::ztk::dialog::FileSort .__tk_filedialog #0
    set ::ztk::dialog::fd(hidden) 1
    ::ztk::dialog::FileList .__tk_filedialog
    check "the hidden files" [names] {Archive src .secret.txt a.txt notes.txt}
    set ::ztk::dialog::fd(name) no
    check "Tab completes a file" [list [::ztk::dialog::FileComplete .__tk_filedialog] $::ztk::dialog::fd(name)] {1 notes.txt}
    set ::ztk::dialog::fd(name) Ar
    ::ztk::dialog::FileComplete .__tk_filedialog
    check "Tab completes a folder with a slash" $::ztk::dialog::fd(name) Archive/
    set ::ztk::dialog::fd(name) zz
    check "no completion moves the focus" [::ztk::dialog::FileComplete .__tk_filedialog] 0
    set ::ztk::dialog::fd(name) src
    ::ztk::dialog::FileOk .__tk_filedialog
    check "a folder in the name opens" [file tail $::ztk::dialog::fd(dir)] src
    check "the path bar ends with the folder" [.__tk_filedialog.path.c.b[expr {[llength [winfo children .__tk_filedialog.path.c]] - 1}] cget -text] src
    key $::t BackSpace
    check "BackSpace goes up" $::ztk::dialog::fd(dir) $::dir
    check "the folder that was open stays selected" [$::t item [$::t selection] -text] src
    key $::t Return
    check "Return opens the folder" [file tail $::ztk::dialog::fd(dir)] src
    event generate .__tk_filedialog <Alt-Key-Up>
    check "Alt-Up goes up" $::ztk::dialog::fd(dir) $::dir
} [list ::ztk::dialog::FileDialog open -initialdir $dir -filetypes {{Text .txt} {All *}}]

check "open: Return on a file is the answer" [run {
    set id [lindex [$::t children {}] 3]
    $::t selection set $id
    $::t focus $id
    key $::t Return
} [list ::ztk::dialog::FileDialog open -initialdir $dir -filetypes {{Text .txt}}]] $dir/notes.txt

check "save: the default extension" [run {
    set ::ztk::dialog::fd(name) draft
    .__tk_filedialog.bot.ok invoke
} [list ::ztk::dialog::FileDialog save -initialdir $dir -defaultextension .txt]] $dir/draft.txt

# A folder dialog is .__tk_choosedir, as in Tk.
set t .__tk_choosedir.main.list.t
check "folder: the open folder" [run {
    .__tk_choosedir.bot.ok invoke
} [list ::ztk::dialog::FileDialog dir -initialdir $dir]] $dir
check "folder: the selected folder" [run {
    check "a folder dialog lists folders" [names] {Archive src}
    $::t selection set [lindex [$::t children {}] 1]
    update
    .__tk_choosedir.bot.ok invoke
} [list ::ztk::dialog::FileDialog dir -initialdir $dir]] $dir/src
set t .__tk_filedialog.main.list.t

check "multiple: the selected files" [run {
    $::t selection set [lrange [$::t children {}] 2 3]
    update
    .__tk_filedialog.bot.ok invoke
} [list ::ztk::dialog::FileDialog open -initialdir $dir -multiple 1 -filetypes {{Text .txt}}]] [list $dir/a.txt $dir/notes.txt]

# The date of a time with no clock command, in UTC from the count of days.
rename ::clock ::clock_
check "a time with no clock command" [list [::ztk::dialog::FileTime 0] [::ztk::dialog::FileTime 951825600] [::ztk::dialog::FileTime 1798761599]] \
    {{} {2000-02-29 12:00 UTC} {2026-12-31 23:59 UTC}}
rename ::clock_ ::clock
check "sizes" [lmap n {1 999 1000 9949 99999 1234567 5000000000000000} { ::ztk::dialog::FileSize $n }] \
    {{1 byte} {999 bytes} {1.0 kB} {9.9 kB} {100 kB} {1.2 MB} {5000 TB}}

exit [expr {$fails > 0}]
