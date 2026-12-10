# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Takes the pictures of examples/platform-gallery.tcl on a phone and a
# tablet into docs/site/shots/, as docs/dev/platform-shots.md lists them.
# Run it from the root of the repository on macOS:
#   ztcl --allow file,channels,exec,env --tclsh tools/gallery-shots.tcl ios|android ?NAMES? ?-ztk ZTK?
# NAMES is a list of the names below, such as {tree canvas}; all of them
# by default. ZTK is the ztk program, zig-out/bin/ztk by default.
#
# For each picture the tool makes an app of the script and a file
# gallery.state with the words of the state, starts it, waits, and takes
# the screen: on iOS from the booted iPhone and iPad of the Simulator (or
# the UDIDs of ZTK_SIMULATOR and ZTK_SIMULATOR_IPAD) with simctl, and on
# Android from the device of adb (or the serials of ANDROID_SERIAL and
# ANDROID_TABLET) with screencap. The system takes the scheme from the
# appearance of the Simulator and the night mode of the device, which the
# tool sets and puts back to light. The pictures are scaled to the sizes
# of the others: 540 wide for a phone. They need the runtimes of
# aarch64-ios-simulator (zig build runtimes) and of aarch64-linux-android
# (zig build android), Xcode, and adb.

set platform [lindex $argv 0]
set argv [lrange $argv 1 end]
set ztk [file normalize zig-out/bin/ztk]
if {[set i [lsearch $argv -ztk]] >= 0} {
    set ztk [file normalize [lindex $argv $i+1]]
    set argv [lreplace $argv $i $i+1]
}
set only [lindex $argv 0]
set root [pwd]
set shots [file join $root docs site shots]
set id org.ztk.galleryshots

# name words schemes device orientation: device is phone or tablet;
# schemes is {light dark}, or {} for a picture in light only with no
# scheme in its name.
set pictures {
    gallery  {}           {light dark} phone  portrait
    tree     tab=tree     {light dark} phone  portrait
    canvas   tab=canvas   {light dark} phone  portrait
    menu     menu=1       {}           phone  portrait
    combo    combo=1      {light dark} phone  portrait
    keyboard focus=entry  {}           phone  portrait
    keyboard-text focus=text {}        phone  portrait
    landscape {}          {light dark} phone  landscape
    tablet   {}           {light dark} tablet portrait
}

proc wanted {name} { expr {$::only eq "" || $name in $::only} }

# The file name of a picture.
proc fileOf {name scheme} {
    set base $::platform-gallery
    if {$name eq "tablet" && $::platform eq "ios"} { set name ipad }
    if {$name ne "gallery"} { append base -$name }
    if {$scheme ne ""} { append base -$scheme }
    return [file join $::shots $base.png]
}

# The app of a state, in a folder of zig-out. Gives the files for ztk
# bundle: the script, with the orientation at its end, and gallery.state.
proc filesOf {words orientation} {
    set dir [file join $::root zig-out gallery-shots]
    file delete -force $dir
    file mkdir $dir
    set f [open [file join $::root examples platform-gallery.tcl]]
    set script [read $f]
    close $f
    if {$orientation eq "landscape"} { append script "\nwm attributes . -orientation landscape\n" }
    set f [open [file join $dir platform-gallery.tcl] w]
    puts -nonewline $f $script
    close $f
    set f [open [file join $dir gallery.state] w]
    puts $f $words
    close $f
    return [list [file join $dir platform-gallery.tcl] [file join $dir gallery.state]]
}

# Scales a picture to W by H pixels. The screen of a device in landscape
# can come upright: it turns by 270 degrees first.
proc fit {file w h} {
    regexp {pixelWidth: (\d+).*pixelHeight: (\d+)} [exec sips -g pixelWidth -g pixelHeight $file] -> pw ph
    if {($pw > $ph) != ($w > $h)} { exec sips -r 270 $file --out $file >/dev/null }
    exec sips -z $h $w $file --out $file >/dev/null
}

proc sizeOf {name orientation} {
    if {$::platform eq "ios"} {
        if {$name eq "tablet"} { return {900 1200} }
        if {$orientation eq "landscape"} { return {1174 540} }
        return {540 1174}
    }
    if {$name eq "tablet"} { return {640 1024} }
    if {$orientation eq "landscape"} { return {1200 540} }
    return {540 1200}
}

if {$platform eq "ios"} {
    set ::env(DEVELOPER_DIR) /Applications/Xcode.app/Contents/Developer
    set booted [exec xcrun simctl list devices booted]
    foreach {dev pattern var} {phone iPhone ZTK_SIMULATOR tablet iPad ZTK_SIMULATOR_IPAD} {
        if {[info exists ::env($var)]} {
            set udid($dev) $::env($var)
        } elseif {[regexp "$pattern\[^\n\]*\\((\[0-9A-F-\]{36})\\) \\(Booted\\)" $booted -> u]} {
            set udid($dev) $u
        }
    }
    proc scheme {dev s} { exec xcrun simctl ui $::udid($dev) appearance $s }
    proc install {dev app} {
        catch {exec xcrun simctl uninstall $::udid($dev) $::id}
        exec xcrun simctl install $::udid($dev) $app
    }
    proc start {dev} { exec xcrun simctl launch $::udid($dev) $::id }
    proc stop {dev} { catch {exec xcrun simctl terminate $::udid($dev) $::id} }
    proc screen {dev file} { exec xcrun simctl io $::udid($dev) screenshot $file 2>@1 }
    proc bundle {files} {
        set app [file join $::root zig-out gallery-shots Gallery.app]
        exec $::ztk bundle -o $app --target aarch64-ios-simulator --id $::id --name Gallery {*}$files 2>@ stderr
        return $app
    }
} elseif {$platform eq "android"} {
    foreach {dev var} {phone ANDROID_SERIAL tablet ANDROID_TABLET} {
        set adb($dev) [list adb]
        if {[info exists ::env(ADB)]} { set adb($dev) [list $::env(ADB)] }
        if {[info exists ::env($var)]} { lappend adb($dev) -s $::env($var) }
        set udid($dev) $var
    }
    if {![info exists ::env(ANDROID_TABLET)]} { unset udid(tablet) }
    proc scheme {dev s} { exec {*}$::adb($dev) shell cmd uimode night [expr {$s eq "dark" ? "yes" : "no"}] }
    proc install {dev apk} {
        catch {exec {*}$::adb($dev) uninstall $::id}
        exec {*}$::adb($dev) install $apk
    }
    proc start {dev} { exec {*}$::adb($dev) shell am start -W -n $::id/android.app.NativeActivity }
    proc stop {dev} { catch {exec {*}$::adb($dev) shell am force-stop $::id} }
    proc screen {dev file} { exec {*}$::adb($dev) exec-out screencap -p > $file }
    proc bundle {files} {
        set apk [file join $::root zig-out gallery-shots gallery.apk]
        exec $::ztk bundle -o $apk --target aarch64-linux-android --id $::id --name Gallery {*}$files 2>@ stderr
        return $apk
    }
} else {
    error "usage: gallery-shots.tcl ios|android ?NAMES? ?-ztk ZTK?"
}

foreach {name words schemes dev orientation} $pictures {
    if {![wanted $name]} continue
    if {![info exists udid($dev)]} {
        puts "$name: no $dev, skipped"
        continue
    }
    set app [bundle [filesOf $words $orientation]]
    install $dev $app
    foreach s [expr {$schemes eq "" ? {{}} : $schemes}] {
        scheme $dev [expr {$s eq "" ? "light" : $s}]
        stop $dev
        start $dev
        # The app draws its first frames, the keyboard and the menu open.
        exec sleep 5
        set out [fileOf $name $s]
        screen $dev $out
        lassign [sizeOf $name $orientation] w h
        fit $out $w $h
        puts "[file tail $out]: [file size $out] bytes"
    }
    stop $dev
    scheme $dev light
}
