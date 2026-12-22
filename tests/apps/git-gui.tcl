# Runs the git gui of the installed git in a new git repository, and uses
# it as a person does: the lists show the changed files and a click on a
# name shows its diff, a click on the icon stages the file, a typed
# message and the button Commit make a commit, and the button Rescan
# finds a later change. git gui has the GPL, so this script only runs it
# and reads its widgets at run time.
# Use: ztk --headless --windowingsystem x11 --allow package,clock,event,env,exec,interp tests/apps/git-gui.tcl WORK ?SHOTS?
# WORK is an empty folder for the test repository. Prints "SKIP" and
# exits with status 77 when git gui is not installed.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

source [file join [file dirname [info script]] lib.tcl]
lassign $argv work app::shots
set argv {}

# The texts of git gui are in English, and the git settings of the user
# are not read.
array set env [list LC_ALL C LANGUAGE C HOME $work GIT_CONFIG_NOSYSTEM 1 GIT_CONFIG_GLOBAL [file join $work gitconfig]]
if {[catch {exec git --exec-path} dir] || ![file exists [set gui [file join $dir git-gui]]]} {
    chan puts stdout "SKIP: git gui is not installed"
    app::RealExit 77
}

proc writeFile {name lines} {
    set f [open $name w]
    chan puts $f [join $lines \n]
    close $f
}
proc numbered {n} {
    set out {}
    for {set i 1} {$i <= $n} {incr i} {lappend out "line $i"}
    return $out
}

set repo [file join $work repo]
file mkdir $repo
cd $repo
exec git init -q -b main
exec git config user.email test@example.com
exec git config user.name Test
writeFile a.txt {{line 1}}
writeFile long.txt {{line 1}}
exec git add a.txt long.txt
exec git commit -q -m "Commit 1"
writeFile a.txt {{line 1} {line 2}}
writeFile long.txt [numbered 200]

set argv0 $gui
app::try "git gui starts" {
    uplevel #0 [list source $gui]
}

# The mapped widgets of a class in their order on the window, from the
# top to the bottom and then from left to right.
proc widgetsOf {class} {
    set out {}
    foreach row [ztk::tree .] {
        lassign $row path c x y w h mapped
        if {$c eq $class && $mapped} {lappend out [list $path $x $y]}
    }
    return [lmap row [lsort -integer -index 2 [lsort -integer -index 1 $out]] {lindex $row 0}]
}

# The button with a label.
proc button {label} {
    foreach b [widgetsOf TButton] {
        if {[$b cget -text] eq $label} {return $b}
    }
    return ""
}

# git gui runs git in the background: waits for a condition, 10 seconds at
# most, and gives its last value.
proc waitFor {condition} {
    for {set i 0} {$i < 100} {incr i} {
        app::settle 100
        if {[uplevel #0 [list expr $condition]]} {return 1}
    }
    return 0
}

proc body {w} {$w get 1.0 end}

# The position of a file name in a list, or an empty string.
proc row {list name} {$list search -exact $name 1.0 end}

# Clicks the icon at the start of the row of a file.
proc clickIcon {list name} {
    lassign [$list bbox "[row $list $name] linestart"] x y w h
    app::click $list [expr {$x + $w / 2}] [expr {$y + $h / 2}]
}

app::settle 500
# Four texts: the two lists at the left, and the diff and the message at
# the right.
set left {}
set right {}
foreach t [widgetsOf Text] {
    if {[lindex [app::box $t] 0] < 100} {lappend left $t} else {lappend right $t}
}
app::check [expr {[llength $left] == 2 && [llength $right] == 2}] "the window has two file lists, a diff, and a message"
lassign $left unstaged staged
lassign $right diff message

app::check [waitFor {[row $unstaged a.txt] ne "" && [row $unstaged long.txt] ne ""}] "the list of the unstaged changes shows a.txt and long.txt"
app::clickText $unstaged [row $unstaged a.txt]
app::check [waitFor {[string match "*+line 2*" [body $diff]]}] "a click on a.txt shows its diff"
app::shot . git-gui

# A diff longer than its window has a scrollbar with a part of the view.
app::clickText $unstaged [row $unstaged long.txt]
app::check [waitFor {[string match "*+line 200*" [body $diff]]}] "a click on long.txt shows its diff"
set view [$diff yview]
set bar ""
foreach s [widgetsOf TScrollbar] {
    if {[winfo parent $s] eq [winfo parent $diff] && [$s cget -orient] eq "vertical"} {set bar $s}
}
app::check [expr {$bar ne "" && [lindex $view 1] < 1 && [$bar get] eq $view}] "the scrollbar of the diff shows the part of the view: $view"
app::shot . git-gui-long

clickIcon $unstaged a.txt
app::check [waitFor {[row $staged a.txt] ne "" && [row $unstaged a.txt] eq ""}] "a click on the icon of a.txt moves it to the staged changes"
app::check [expr {[exec git diff --cached --name-only] eq "a.txt"}] "git has only a.txt in its index"

app::click $message
app::type . "Commit 2"
app::check [string match "Commit 2*" [body $message]] "the message has the typed text"
app::shot . git-gui-staged
app::click [button Commit]
app::check [waitFor {[row $staged a.txt] eq "" && [exec git log -1 --format=%s] eq "Commit 2"}] "the button Commit makes the commit Commit 2"
app::check [expr {[exec git show --format= --name-only HEAD] eq "a.txt"}] "the commit has only a.txt"
app::check [waitFor {[string trim [body $message]] eq ""}] "the message is empty after the commit"

writeFile a.txt {{line 1} {line 2} {line 3}}
app::click [button Rescan]
app::check [waitFor {[row $unstaged a.txt] ne ""}] "the button Rescan finds the new change of a.txt"
app::clickText $unstaged [row $unstaged a.txt]
app::check [waitFor {[string match "*+line 3*" [body $diff]]}] "the diff shows the new line"
app::noErrors "git gui"
app::done
