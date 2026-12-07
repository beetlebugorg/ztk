# SPDX-License-Identifier: BSD-2-Clause
# Takes the pictures of the gallery of the home page with ztk::snapshot,
# in the light and the dark scheme, into docs/site/shots/. Run it from
# the root of the repository on macOS:
#   ztcl --allow file,channels,exec,env --tclsh tools/showcase-shots.tcl ?-only NAMES? ?ZTK?
# ZTK is the ztk program, zig-out/bin/ztk by default. -only takes a list
# of the names below, such as {ios android}.
#
# widgets and desktop: for each picture the tool runs ZTK headless on
# this file with the word snap, which sources the project of
# examples/showcase/ and writes the PNG of ztk::snapshot of ".", at
# scale 2, into showcase-NAME-SCHEME.png.
#
# ios and android: the tool makes an app of the project with a script of
# its own as the main script, which shows the list, then the form of the
# first trail, and writes the PNG of ztk::snapshot of each into a file of
# the app. The iOS app runs in the booted iPhone of the Simulator (or the
# UDID of ZTK_SIMULATOR), and the Android app on the device of adb (or
# the serial of ANDROID_SERIAL). The system takes the scheme from the
# appearance of the Simulator and the night mode of the device, which the
# tool sets. The pictures are showcase-PLATFORM-list-SCHEME.png and
# showcase-PLATFORM-form-SCHEME.png, at 1688 pixels high, as the other
# pictures of a phone. They need the runtimes of aarch64-ios-simulator
# (zig build runtimes) and of aarch64-linux-android (zig build android),
# Xcode, and adb.

if {[lindex $argv 0] eq "snap"} {
    lassign $argv - project out
    cd $project
    source main.tcl
    update
    set f [open $out wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
    exit
}

# The main script of the app of the pictures of a phone.
set shot_script {
# Shows the list, then the form of the first trail, and writes the PNG
# of ztk::snapshot of each to a file of the app. The file shot-done
# tells the tool that both are there.
proc shot {name} {
    set f [open shot-$name.png wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
}
source [file join [file dirname [info script]] main.tcl]
after 2000 {
    shot list
    $::list invoke 0 0
    after 1500 {
        shot form
        close [open shot-done w]
    }
}
}

set only {}
if {[lindex $argv 0] eq "-only"} {
    set only [lindex $argv 1]
    set argv [lrange $argv 2 end]
}
set ztk [file normalize [expr {[llength $argv] ? [lindex $argv 0] : "zig-out/bin/ztk"}]]
set root [pwd]
set shots [file join $root docs site shots]
proc wanted {name} { expr {$::only eq "" || $name in $::only} }

# name size flags
set shows {
    widgets 960x500 {}
    desktop 900x560 {}
}
foreach {name size flags} $shows {
    if {![wanted $name]} continue
    foreach scheme {light dark} {
        set out [file join $shots showcase-$name-$scheme.png]
        set args [list --headless --scale 2 --size $size {*}$flags]
        if {$scheme eq "dark"} { lappend args --dark }
        exec $ztk {*}$args [info script] snap \
            [file join $root examples showcase $name] $out 2>@ stderr
        puts "$name $scheme: [file size $out] bytes"
    }
}

# The app of the pictures of a phone, in a folder of zig-out: the files
# of the project, and shot.tcl as the main script. Gives the folder and
# the files for ztk bundle.
proc appOf {platform} {
    set dir [file join $::root zig-out showcase-$platform]
    file delete -force $dir
    file mkdir $dir
    set f [open [file join $dir shot.tcl] w]
    puts -nonewline $f $::shot_script
    close $f
    set files [list [file join $dir shot.tcl]]
    foreach src [glob [file join $::root examples showcase $platform *.tcl]] {
        file copy $src $dir
        lappend files [file join $dir [file tail $src]]
    }
    return [list $dir $files]
}

# Waits up to 60 s for the script `test` to give 1.
proc await {what test} {
    for {set i 0} {$i < 120} {incr i} {
        if {[uplevel #0 $test]} return
        exec sleep 0.5
    }
    error "showcase-shots: no $what after 60 s"
}

# Makes the picture of a phone 1688 pixels high, as the others.
proc fit {file} {
    exec sips --resampleHeight 1688 $file --out $file >/dev/null
}

if {[wanted ios]} {
    set ::env(DEVELOPER_DIR) /Applications/Xcode.app/Contents/Developer
    if {[info exists ::env(ZTK_SIMULATOR)]} {
        set udid $::env(ZTK_SIMULATOR)
    } else {
        regexp {iPhone[^(]*\(([0-9A-F-]+)\) \(Booted\)} [exec xcrun simctl list devices booted] -> udid
    }
    if {![info exists udid]} { error "showcase-shots: no booted iPhone in the Simulator; give ZTK_SIMULATOR" }
    lassign [appOf ios] dir files
    set app [file join $dir Trails.app]
    exec $ztk bundle -o $app --allow file,channels --target aarch64-ios-simulator --id org.ztk.showcase {*}$files 2>@ stderr
    exec xcrun simctl install $udid $app
    # The files of an iOS app are in Library/Application Support/app of
    # its data container.
    set at [file join [exec xcrun simctl get_app_container $udid org.ztk.showcase data] Library "Application Support" app]
    proc found {name} { glob -nocomplain -directory $::at $name }
    foreach scheme {light dark} {
        exec xcrun simctl ui $udid appearance $scheme
        catch {exec xcrun simctl terminate $udid org.ztk.showcase}
        foreach f [concat [found shot-done] [found shot-list.png] [found shot-form.png]] { file delete $f }
        exec xcrun simctl launch $udid org.ztk.showcase
        await "pictures of iOS" {llength [found shot-done]}
        foreach part {list form} {
            set out [file join $shots showcase-ios-$part-$scheme.png]
            file copy -force [file join $at shot-$part.png] $out
            fit $out
            puts "ios $part $scheme: [file size $out] bytes"
        }
        exec xcrun simctl terminate $udid org.ztk.showcase
    }
    exec xcrun simctl ui $udid appearance light
}

if {[wanted android]} {
    set adb [list adb]
    if {[info exists ::env(ADB)]} { set adb [list $::env(ADB)] }
    if {[info exists ::env(ANDROID_SERIAL)]} { lappend adb -s $::env(ANDROID_SERIAL) }
    lassign [appOf android] dir files
    set apk [file join $dir trails.apk]
    exec $ztk bundle -o $apk --allow file,channels --target aarch64-linux-android --id org.ztk.showcase --name Trails {*}$files 2>@ stderr
    catch {exec {*}$adb uninstall org.ztk.showcase}
    exec {*}$adb install $apk
    # The files of the app are in files/app, which run-as reads.
    proc onApp {args} { exec {*}$::adb shell run-as org.ztk.showcase {*}$args }
    foreach scheme {light dark} {
        exec {*}$adb shell cmd uimode night [expr {$scheme eq "dark" ? "yes" : "no"}]
        exec {*}$adb shell am force-stop org.ztk.showcase
        catch {onApp rm -f files/app/shot-done files/app/shot-list.png files/app/shot-form.png}
        exec {*}$adb shell am start -W -n org.ztk.showcase/android.app.NativeActivity
        await "pictures of Android" {expr {![catch {onApp ls files/app/shot-done}]}}
        foreach part {list form} {
            set out [file join $shots showcase-android-$part-$scheme.png]
            exec {*}$adb exec-out run-as org.ztk.showcase cat files/app/shot-$part.png > $out
            fit $out
            puts "android $part $scheme: [file size $out] bytes"
        }
        exec {*}$adb shell am force-stop org.ztk.showcase
    }
    exec {*}$adb shell cmd uimode night no
}
