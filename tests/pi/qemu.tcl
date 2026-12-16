# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The test of the image of ztk for the Raspberry Pi (ztcl#2440): boots
# the image of `zig build pi` in QEMU raspi3b, waits for the line
# "tclos: ztk running" on the UART, takes a picture of the screen with
# the monitor command screendump, and checks the window of
# tests/pi/hello.tcl in it:
#
#   - the picture is 800 by 480 pixels,
#   - the corners have the background #204060,
#   - the band of the label has white pixels of its text,
#   - the area of the button has pixels of other colors.
#
#   zig build pi
#   ztcl --allow file,channels,exec,env,event --tclsh tests/pi/qemu.tcl ?IMAGE?
#
# The UART goes to a file and the monitor to the standard input of QEMU.
# The test fails after 60 seconds with no ready line. It prints the
# CRC-32 of the picture.

set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set img [file join $root zig-out pi kernel8.img]
if {[llength $argv] > 0} {set img [lindex $argv 0]}

if {[auto_execok qemu-system-aarch64] eq ""} {
    puts stderr "qemu.tcl: no qemu-system-aarch64 on the PATH"
    exit 2
}
set dir [file join [expr {[info exists env(TMPDIR)] ? $env(TMPDIR) : "/tmp"}] ztk-pi-[pid]]
file mkdir $dir
set uart [file join $dir uart.txt]
set dump [file join $dir screen.ppm]

proc readFile {path {binary 0}} {
    set f [open $path r]
    if {$binary} {fconfigure $f -translation binary}
    set data [read $f]
    close $f
    return $data
}

proc finish {code msg} {
    global q dir
    if {[info exists q]} {
        catch {puts $q quit; flush $q}
        catch {close $q}
    }
    file delete -force $dir
    puts $msg
    exit $code
}

set q [open |[list timeout 60 qemu-system-aarch64 -M raspi3b -kernel $img \
    -serial file:$uart -display none -monitor stdio -no-reboot 2>@1] r+]
fconfigure $q -buffering line -blocking 0

set ok 0
set text ""
for {set i 0} {$i < 300} {incr i} {
    after 200
    catch {read $q}
    if {[file exists $uart]} {
        set text [string map {\r ""} [readFile $uart]]
        if {[string match "*tclos: ztk running*" $text]} {set ok 1; break}
        if {[string match "*tclos: no*" $text] || [string match "*panic*" $text] || [string match "*error*" $text]} {
            finish 1 "FAIL: the image failed\n$text"
        }
    }
}
if {!$ok} {finish 1 "FAIL: no ready line in 60 seconds\n$text"}
# Two frames for the first present.
after 500

puts $q "screendump $dump -f ppm"
flush $q
set size -1
for {set i 0} {$i < 50} {incr i} {
    after 100
    catch {read $q}
    if {[file exists $dump] && [file size $dump] == $size && $size > 0} break
    if {[file exists $dump]} {set size [file size $dump]}
}
if {![file exists $dump]} {finish 1 "FAIL: no screendump"}
set data [readFile $dump 1]

if {![regexp -indices {^P6\s+(\d+)\s+(\d+)\s+(\d+)\s} $data all]} {finish 1 "FAIL: the picture is not a PPM file"}
regexp {^P6\s+(\d+)\s+(\d+)\s+(\d+)\s} $data -> pw ph pmax
if {$pw != 800 || $ph != 480} {finish 1 "FAIL: the picture is ${pw}x$ph, not 800x480"}
set pixels [string range $data [expr {[lindex $all 1] + 1}] end]

proc pixel {x y} {
    global pixels pw
    binary scan [string range $pixels [expr {($y * $pw + $x) * 3}] [expr {($y * $pw + $x) * 3 + 2}]] cucucu r g b
    return [list $r $g $b]
}

set bg {32 64 96}
foreach {x y} {2 2 797 2 2 477 797 477} {
    if {[pixel $x $y] ne $bg} {finish 1 "FAIL: the pixel $x,$y is [pixel $x $y], not the background $bg"}
}
# The label: white text in the rows from 60 to 120.
set white 0
for {set y 60} {$y < 120} {incr y 2} {
    for {set x 200} {$x < 600} {incr x 2} {
        lassign [pixel $x $y] r g b
        if {$r > 200 && $g > 200 && $b > 200} {incr white}
    }
}
if {$white < 50} {finish 1 "FAIL: the label has $white white pixels"}
# The button: pixels that are not the background, below the label.
set other 0
for {set y 120} {$y < 220} {incr y 2} {
    for {set x 300} {$x < 500} {incr x 2} {
        if {[pixel $x $y] ne $bg} {incr other}
    }
}
if {$other < 50} {finish 1 "FAIL: no button below the label"}
finish 0 "ok: 800x480, label $white, button $other, crc32 [format %08x [zlib crc32 $pixels]]"
