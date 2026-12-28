# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Draws the samples of the widgets and the dialogs: each script of
# docs/samples/ in each look of ztk, light and dark, on the headless
# backend with the CPU renderer and the built-in fonts. The same program
# gives the same bytes at each run.
#
#   ztk --headless --allow exec,file,channels,event tools/samples.tcl OUT ?-repeat? ?-only NAME,NAME?
#   ztk --headless --allow exec,file,channels,event tools/samples.tcl -check
#
# With -check it draws no picture: it only checks that each widget of the
# reference has its sample script, also a widget that came after the last
# release. The lander runs it (tools/land.tcl), so a new widget with no
# sample fails on the day it comes, and not in the build of the site
# after its release.
#
# The looks:
#
#   linux    the look of ztk on Linux (the default), at a scale of 2
#   windows  the Fluent look of Windows (--look windows), at a scale of 2
#   macos    the Aqua look of macOS (--look macos), at a scale of 2
#   mobile   the look on a touch screen (--touch), at a scale of 3, as on
#            a phone; iOS and Android have the same look
#
# The picture of the script docs/samples/NAME.tcl in a look and a scheme
# is OUT/NAME/LOOK-SCHEME.png. A sample script builds its widgets in
# ".", and its first lines can set:
#
#   # size: WxH     the size of "." in logical pixels (default 280x180)
#   # dialog: 1     the picture is the newest toplevel after 500 ms, for
#                   a dialog such as tk_messageBox, not "."
#   # wait: MS      the picture is taken MS milliseconds after the script,
#                   for a widget that shows after a delay, such as a
#                   tooltip (default: after 10 frames)
#
# The file dialogs are the ones that ztk draws (ZTK_FILE_DIALOGS=0), and
# a dialog sample shows the fixed folder of `fakefs` below in place of
# the disk, with the times in UTC, so its picture is the same on each
# machine.
#
# The picture of "." is the whole window with its popups, such as an
# open menu. OUT/boxes.txt has the box of the widgets in each picture,
# for the thumbnails of the contact sheets. The check after the run:
#
# - each widget of the reference (the folders of `tools/refdoc.tcl
#   looks`) has a sample script, so each widget page gets a sample;
# - each sample has its picture in each look and each scheme;
# - in each row of a grid of a sample, a label is at least 4 logical
#   pixels from the widget after it.
#
# With -repeat, it draws each picture again in a temporary folder and
# checks that the bytes are the same. It prints the counts and the
# kilobytes of each look.

set looks {
    linux   {--scale 2}
    windows {--scale 2 --look windows}
    macos   {--scale 2 --look macos}
    mobile  {--scale 3 --touch}
}
set schemes {light dark}

proc usage {} {
    puts stderr "usage: ztk --headless --allow exec,file,channels,event tools/samples.tcl OUT ?-repeat? ?-only NAME,NAME?"
    puts stderr "       ztk --headless --allow exec,file,channels,event tools/samples.tcl -check"
    exit 2
}

set out ""
set repeat 0
set check 0
set only {}
for {set i 0} {$i < [llength $argv]} {incr i} {
    set a [lindex $argv $i]
    switch -- $a {
        -repeat { set repeat 1 }
        -check { set check 1 }
        -only { set only [split [lindex $argv [incr i]] ,] }
        default { if {$out ne "" || [string match -* $a]} usage; set out $a }
    }
}
if {$check ? $out ne "" || $repeat || [llength $only] : $out eq ""} usage

set ztk [info nameofexecutable]
set root [file dirname [file dirname [file normalize [info script]]]]
if {$check} {
    set tmp [file join [pwd] .samples-tmp-[pid]]
    file mkdir $tmp
} else {
    set tmp [file join [file dirname [file normalize $out]] samples-tmp-[pid]]
    file mkdir $out $tmp
}

# The samples: name, size, dialog, and body.
set samples {}
set skipped {}
foreach path [lsort [glob -directory [file join $root docs samples] *.tcl]] {
    set name [file rootname [file tail $path]]
    if {[llength $only] && $name ni $only} continue
    set fh [open $path r]
    fconfigure $fh -encoding utf-8
    set body [read $fh]
    close $fh
    set size 280x180
    set dialog 0
    set wait 0
    regexp -line {^# size: (\d+x\d+)$} $body -> size
    regexp -line {^# wait: (\d+)$} $body -> wait
    regexp -line {^# dialog: (1)$} $body -> dialog
    # A ztk with no drawn file dialog on a fixed folder, such as the
    # release that builds the site before it has `::ztk::dialog::Fs`,
    # draws no sample of a file dialog.
    if {$dialog && [regexp {tk_get(Open|Save)File|tk_chooseDirectory} $body]
            && [info procs ::ztk::dialog::Fs] eq ""} {
        lappend skipped $name
        continue
    }
    lappend samples [list $name $size $dialog $body $wait]
}

# The folder of the file dialogs in the samples: a home folder with the
# usual folders and a few files, each with a fixed size and time.
set fakefs [dict create home /u/ada items {}]
foreach {path v} {
    /u {d 1796536000} /u/ada {d 1796536000}
    /u/ada/Desktop {d 1796536000} /u/ada/Documents {d 1796626000}
    /u/ada/Downloads {d 1796716000} /u/ada/Pictures {d 1796436000}
    /u/ada/budget.csv {f 18432 1796346000} /u/ada/notes.txt {f 2310 1796656000}
    /u/ada/report.md {f 7420 1796706000} /u/ada/todo.txt {f 512 1796736000}
    /u/ada/Documents/letter.txt {f 1204 1796626000}
} {
    dict set fakefs items $path $v
}

# The script of one job: the sample in a window of its size. A dialog
# job writes the picture of the newest toplevel with ztk::snapshot.
proc script {size dialog body file wait} {
    set s "wm geometry . $size\n"
    if {$dialog} {
        append s [list set ::ztk::dialog::fakefs $::fakefs] \n
        append s [string map [list @FILE@ [list $file]] {
after 500 {
    set tops {}
    foreach w [winfo children .] {
        if {[winfo toplevel $w] eq $w && [winfo ismapped $w]} { lappend tops $w }
    }
    if {![llength $tops]} { puts stderr "no dialog is open"; exit 1 }
    set fh [open @FILE@ wb]
    puts -nonewline $fh [binary decode base64 [ztk::snapshot [lindex $tops end]]]
    close $fh
    exit
}
}]
    }
    append s $body "\n"
    # The gap check (the owner, 2026-12-09: a label touched its entry): in
    # each row of a grid, a label and the widget after it have at least 4
    # logical pixels between them. A message on stderr fails the sample.
    append s {
update
proc ::sampleGaps {w} {
    foreach c [winfo children $w] { sampleGaps $c }
    set rows {}
    foreach k [grid slaves $w] {
        set i [grid info $k]
        dict lappend rows [dict get $i -row] [list [dict get $i -column] $k]
    }
    dict for {r l} $rows {
        set l [lsort -integer -index 0 $l]
        foreach a [lrange $l 0 end-1] b [lrange $l 1 end] {
            set ka [lindex $a 1]
            set kb [lindex $b 1]
            if {[winfo class $ka] ni {Label TLabel}} continue
            set gap [expr {[winfo x $kb] - [winfo x $ka] - [winfo width $ka]}]
            if {$gap < 4} { puts stderr "the label $ka is $gap px from $kb: give it -padx {0 8}" }
        }
    }
}
sampleGaps .
}
    # With `# wait: MS`, --screenshot writes the last frame at the exit.
    if {$wait > 0} { append s "after $wait {update; exit}\n" }
    return $s
}

# The jobs run at the same time, 4 at once: each a pipe of ztk.
set jobs {}
proc queue {dir} {
    global samples looks schemes tmp jobs
    foreach sample $samples {
        lassign $sample name size dialog body wait
        file mkdir [file join $dir $name]
        foreach {look flags} $looks {
            foreach scheme $schemes {
                set file [file join $dir $name $look-$scheme.png]
                set script [file join $tmp $name-$look-$scheme.tcl]
                set fh [open $script w]
                fconfigure $fh -encoding utf-8
                puts -nonewline $fh [script $size $dialog $body $file $wait]
                close $fh
                set cmd [list --headless {*}$flags {*}[expr {$scheme eq "dark" ? "--dark" : ""}] \
                    --allow file,channels,event,webview]
                if {!$dialog && $wait > 0} { lappend cmd --screenshot $file }
                if {!$dialog && $wait == 0} { lappend cmd --exit-after-frames 10 --screenshot $file }
                lappend jobs [list $name $look $scheme $file [list {*}$cmd $script]]
            }
        }
    }
}

set running 0
set failed {}
proc next {} {
    global jobs running ztk
    while {$running < 4 && [llength $jobs]} {
        set job [lindex $jobs 0]
        set jobs [lrange $jobs 1 end]
        lassign $job name look scheme file cmd
        file delete $file
        set ch [open |[list env ZTK_NO_ANIMATION=1 ZTK_FILE_DIALOGS=0 TZ=UTC $ztk {*}$cmd 2>@1] r]
        fconfigure $ch -blocking 0
        fileevent $ch readable [list done $ch $name $look $scheme $file]
        incr running
    }
    if {!$running && ![llength $jobs]} { set ::finished 1 }
}

proc done {ch name look scheme file} {
    global running failed
    append ::output($ch) [read $ch]
    if {![eof $ch]} return
    fconfigure $ch -blocking 1
    set lines [lmap l [split [string trim $::output($ch)] \n] {
        if {$l eq "" || [string match "frames: *" $l] || [string match "ztk: slow frame *" $l]} continue
        set l
    }]
    unset ::output($ch)
    if {[catch {close $ch} e] || [llength $lines] || ![file isfile $file]} {
        lappend failed "$name $look $scheme: [join $lines {; }]"
    }
    incr running -1
    next
}

proc runAll {dir} {
    queue $dir
    next
    vwait ::finished
}

if {!$check} { runAll $out }

# The checks.
set fh [open |[list $ztk --headless --allow interp,exec [file join $root tools refdoc.tcl] looks [file join $tmp looks.txt]] r]
close $fh
set fh [open [file join $tmp looks.txt] r]
set widgets {}
foreach item [split [string trim [read $fh]] \n] {
    set dir [file dirname [dict get $item file]]
    if {$dir ni $widgets} { lappend widgets $dir }
}
close $fh
set names [lmap s $samples { lindex $s 0 }]
set missing {}
if {![llength $only]} {
    foreach w $widgets {
        if {$w ni $names && $w ni $skipped} { lappend missing "docs/samples/$w.tcl" }
    }
}
# With no widget, each check passes and tests no sample: a broken
# tools/refdoc.tcl fails here.
if {![llength $widgets]} {
    file delete -force $tmp
    puts stderr "samples: tools/refdoc.tcl looks gave no widget"
    exit 1
}
if {$check} {
    file delete -force $tmp
    foreach m $missing { puts stderr "samples: missing $m" }
    puts "samples: [llength $widgets] widgets, [llength $missing] with no sample"
    exit [expr {[llength $missing] ? 1 : 0}]
}
set bytes {}
set count 0
foreach name $names {
    foreach {look flags} $looks {
        foreach scheme $schemes {
            set file [file join $out $name $look-$scheme.png]
            if {![file isfile $file]} { lappend missing $file; continue }
            dict incr bytes $look [file size $file]
            incr count
        }
    }
}

if {$repeat && ![llength $failed]} {
    set again [file join $tmp again]
    runAll $again
    foreach name $names {
        foreach {look flags} $looks {
            foreach scheme $schemes {
                set a [file join $out $name $look-$scheme.png]
                set b [file join $again $name $look-$scheme.png]
                if {![file isfile $a] || ![file isfile $b]} continue
                set fa [open $a rb]; set da [read $fa]; close $fa
                set fb [open $b rb]; set db [read $fb]; close $fb
                if {$da ne $db} { lappend failed "$name $look $scheme: the bytes differ between two runs" }
            }
        }
    }
}
file delete -force $tmp

# The box of the widgets in a picture: the part that is not the color of
# the background (the pixel at the top left), on a copy at 1/4 of the
# size, with 8 logical pixels more on each side. The thumbnail of a
# contact sheet shows only this box. Gives x0 y0 x1 y1 in pixels of the
# picture.
proc box {file scale} {
    set img [image create photo -file $file]
    set w [image width $img]
    set h [image height $img]
    set small [image create photo]
    $small copy $img -subsample 4 4
    set rows [$small data]
    image delete $img $small
    set bg [lindex $rows 0 0]
    set x0 $w; set y0 $h; set x1 0; set y1 0
    set y 0
    foreach row $rows {
        set x 0
        foreach p $row {
            if {$p ne $bg} {
                if {$x * 4 < $x0} { set x0 [expr {$x * 4}] }
                if {$x * 4 + 4 > $x1} { set x1 [expr {$x * 4 + 4}] }
                if {$y * 4 < $y0} { set y0 [expr {$y * 4}] }
                if {$y * 4 + 4 > $y1} { set y1 [expr {$y * 4 + 4}] }
            }
            incr x
        }
        incr y
    }
    if {$x1 <= $x0 || $y1 <= $y0} { return [list 0 0 $w $h] }
    set pad [expr {8 * $scale}]
    list [expr {max(0, $x0 - $pad)}] [expr {max(0, $y0 - $pad)}] \
        [expr {min($w, $x1 + $pad)}] [expr {min($h, $y1 + $pad)}]
}

# OUT/boxes.txt: a line "NAME/LOOK x0 y0 x1 y1" for each sample and look,
# the box that holds the widgets in light and in dark.
if {![llength $failed] && ![llength $missing]} {
    set lines {}
    foreach name $names {
        foreach {look flags} $looks {
            set scale [lindex $flags [expr {[lsearch $flags --scale] + 1}]]
            lassign [box [file join $out $name $look-light.png] $scale] a0 b0 a1 b1
            lassign [box [file join $out $name $look-dark.png] $scale] c0 d0 c1 d1
            lappend lines "$name/$look [expr {min($a0, $c0)}] [expr {min($b0, $d0)}] [expr {max($a1, $c1)}] [expr {max($b1, $d1)}]"
        }
    }
    set fh [open [file join $out boxes.txt] w]
    puts -nonewline $fh [join $lines \n]\n
    close $fh
}

foreach f [lrange $failed 0 19] { puts stderr "samples: $f" }
foreach m [lrange $missing 0 19] { puts stderr "samples: missing $m" }
set kb [join [lmap {look n} $bytes { format "%s %d KB" $look [expr {$n / 1024}] }] ", "]
puts "samples: [llength $names] samples, $count pictures: $kb"
exit [expr {[llength $failed] || [llength $missing] ? 1 : 0}]
