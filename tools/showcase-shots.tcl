# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Takes the pictures of the gallery of the home page, with ztk::snapshot and
# the screen of a phone, in the light and the dark scheme, into
# docs/site/shots/. Run it from the root of the repository on macOS:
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
# first trail. At each the tool takes the real screen of the device in
# its frame, with the bars of the system, so the pictures show the
# insets: an app cannot take the bars of the system itself. The bars show
# what the device shows: the tool sets no time and no icons.
#
# iOS: the app runs in the booted iPhone of the Simulator (or the UDID of
# ZTK_SIMULATOR). Open Device Hub of Xcode on that iPhone, make its
# window tall, and zoom to fit: the tool takes that window
# (tools/macos/window-id.swift), keeps the device, and makes the white of
# the window around the frame transparent (matte).
#
# Android: the app runs on the device of adb (or the serial of
# ANDROID_SERIAL), and screencap takes the screen. The tool puts it in
# the frame of the Pixel 7 as the emulator draws it with -skin pixel_7:
# the image back.webp under the screen at 59,58, and the image mask.webp,
# the round corners and the hole of the camera, over it. The files are
# the device art of Android Studio (Apache License 2.0) at the commit
# below, fetched once into zig-out/skins. The system takes the scheme from the
# appearance of the Simulator and the night mode of the device, which the
# tool sets. The pictures are showcase-PLATFORM-list-SCHEME.png and
# showcase-PLATFORM-form-SCHEME.png, at 1688 pixels high, as the other
# pictures of a phone. They need the runtimes of aarch64-ios-simulator
# (zig build runtimes) and of aarch64-linux-android (zig build android),
# Xcode, and adb.

# The callouts of the picture of the widgets on the home page: the text,
# the widget, the side of the widget that the dot is on, and the place of
# the dot along that side, from 0 to 1 (0.5 when it is not given). A
# change of the layout moves the dots with the widgets.
set callouts {
    ttk::button      .buttons.p  left
    ttk::labelframe  .buttons    left:0.85
    ttk::scale       .range.s    left
    ttk::progressbar .range.p    left
    ttk::treeview    .table.t    left
    ttk::entry       .input.e    top
    ttk::radiobutton .choices.ra right
    {Switch style}   .choices.s2 right
    ttk::treeview    .tree.t     right
    canvas           .shapes.c   right
}

if {[lindex $argv 0] eq "snap"} {
    lassign $argv - project out points
    cd $project
    source main.tcl
    update
    set f [open $out wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
    # The points of the callouts, in the logical pixels of the window.
    if {$points ne ""} {
        set f [open $points w]
        puts $f "[winfo width .] [winfo height .]"
        foreach {text w place} $callouts {
            lassign [split $place :] side at
            if {$at eq ""} { set at 0.5 }
            set x [winfo rootx $w]; set y [winfo rooty $w]
            set ww [winfo width $w]; set h [winfo height $w]
            switch $side {
                left  { puts $f [list $text left $x [expr {$y + $h * $at}]] }
                right { puts $f [list $text right [expr {$x + $ww}] [expr {$y + $h * $at}]] }
                top   { puts $f [list $text top [expr {$x + $ww * $at}] $y] }
            }
        }
        close $f
    }
    exit
}

# Writes the SVG of the picture of the widgets in docs/site/index.html
# from the points of the callouts: the picture is 860 wide at (230, 126)
# of the view box, a callout on the left ends its line at 208, one on
# the right at 1112, and one on the top at 104.
proc writeSvg {points} {
    set f [open $points]; set lines [split [string trim [read $f]] \n]; close $f
    lassign [lindex $lines 0] pw ph
    set k [expr {860.0 / $pw}]
    set ih [expr {round($ph * $k)}]
    set vh [expr {max(700, 126 + $ih + 80)}]
    set fmt {%.0f}
    set calls ""
    foreach line [lrange $lines 1 end] {
        lassign $line text side x y
        set dx [format $fmt [expr {230 + $x * $k}]]
        set dy [format $fmt [expr {126 + $y * $k}]]
        switch $side {
            left  { append calls "<line x1=\"208\" y1=\"$dy\" x2=\"$dx\" y2=\"$dy\"/><circle cx=\"$dx\" cy=\"$dy\" r=\"5\"/><text x=\"200\" y=\"[expr {$dy + 6}]\" text-anchor=\"end\">$text</text>" }
            right { append calls "<line x1=\"1112\" y1=\"$dy\" x2=\"$dx\" y2=\"$dy\"/><circle cx=\"$dx\" cy=\"$dy\" r=\"5\"/><text x=\"1120\" y=\"[expr {$dy + 6}]\" text-anchor=\"start\">$text</text>" }
            top   { append calls "<line x1=\"$dx\" y1=\"104\" x2=\"$dx\" y2=\"$dy\"/><circle cx=\"$dx\" cy=\"$dy\" r=\"5\"/><text x=\"$dx\" y=\"96\" text-anchor=\"middle\">$text</text>" }
        }
    }
    set index [file join $::root docs site index.html]
    set f [open $index]; set html [read $f]; close $f
    # The SVG ends at its first </svg>. A regular expression of Tcl takes
    # its greed from its first quantifier, so ".*?</svg>" after "[^"]*"
    # went to the last </svg> of the page and took the other slides.
    set re {<svg class="hg-wide" viewBox="[^"]*"( role="img" aria-label="A sheet of ztk widgets[^"]*")><clipPath id="hgc-w">}
    if {![regexp -indices $re $html at]} { error "no SVG of the widgets in $index" }
    regexp $re $html - aria
    set end [string first </svg> $html [lindex $at 1]]
    if {$end < 0} { error "the SVG of the widgets in $index has no end" }
    set all [string range $html [lindex $at 0] [expr {$end + 5}]]
    set box "x=\"230\" y=\"126\" width=\"860\" height=\"$ih\""
    set svg "<svg class=\"hg-wide\" viewBox=\"0 0 1340 $vh\"$aria><clipPath id=\"hgc-w\"><rect $box rx=\"10\"/></clipPath><image class=\"lt\" href=\"assets/shots/showcase-widgets-light.png\" $box clip-path=\"url(#hgc-w)\"/><image class=\"dk\" href=\"assets/shots/showcase-widgets-dark.png\" $box clip-path=\"url(#hgc-w)\"/><rect class=\"hg-edge\" $box rx=\"10\"/><g class=\"hg-call\">$calls</g></svg>"
    set html [string map [list $all $svg] $html]
    regsub {(<img src="assets/shots/showcase-widgets-light.png" width=")[0-9]+(" height=")[0-9]+(")} $html "\\1$pw\\2$ph\\3" html
    set f [open $index w]; puts -nonewline $f $html; close $f
    puts "widgets: callouts written to docs/site/index.html"
}

# The main script of the app of the pictures of a phone.
set shot_script {
# Shows the list, then the form of the first trail. The file ready-list
# tells the tool to take the screen of the list; the tool then writes
# go-form, and the file ready-form tells it to take the screen of the
# form.
source [file join [file dirname [info script]] main.tcl]
proc mark {name} { close [open $name w] }
proc waitFor {name script} {
    if {[file exists $name]} {
        uplevel #0 $script
    } else {
        after 200 [list waitFor $name $script]
    }
}
after 2000 {
    mark ready-list
    waitFor go-form {
        $::list invoke 0 0
        after 1500 { mark ready-form }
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
    widgets 960x524 {}
    desktop 900x560 {}
}
foreach {name size flags} $shows {
    if {![wanted $name]} continue
    foreach scheme {light dark} {
        set out [file join $shots showcase-$name-$scheme.png]
        set args [list --headless --scale 2 --size $size {*}$flags]
        if {$scheme eq "dark"} { lappend args --dark }
        set points [expr {$name eq "widgets" && $scheme eq "light" ? [file join $root zig-out showcase-points.txt] : ""}]
        exec $ztk {*}$args [info script] snap \
            [file join $root examples showcase $name] $out $points 2>@ stderr
        puts "$name $scheme: [file size $out] bytes"
        if {$points ne ""} { writeSvg $points }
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

# The device art of the Pixel 7 in Android Studio, at a fixed commit.
set skin_commit b52dc2b86a7318422181c16032389a56b2392341
set skin_url https://android.googlesource.com/platform/tools/adt/idea/+/$skin_commit/artwork/resources/device-art-resources/pixel_7

# The folder of the device art, fetched the first time.
proc skin {} {
    set dir [file join $::root zig-out skins pixel_7]
    file mkdir $dir
    foreach f {back.webp mask.webp} {
        set at [file join $dir $f]
        if {[file exists $at]} continue
        # Gitiles gives a file as base64 with ?format=TEXT.
        set text [exec curl -sSf "$::skin_url/$f?format=TEXT"]
        set out [open $at wb]
        puts -nonewline $out [binary decode base64 $text]
        close $out
    }
    return $dir
}

# Puts the screen of the Android device in `file` into the frame of the
# Pixel 7, as the emulator does.
proc pixelFrame {file} {
    set dir [skin]
    exec magick -quiet [file join $dir back.webp] $file -geometry +59+58 -compose over -composite \
        [file join $dir mask.webp] -geometry +59+58 -compose over -composite -define png:color-type=6 $file
}

# Takes the window of Device Hub into `file`: the device in its frame,
# with the white of the window around it made transparent. The edge of
# the frame mixes its gray rim (44) with the white: those pixels get the
# gray of the rim and the part of it as their alpha, so the frame has no
# white edge on a dark page.
proc deviceWindow {file} {
    set id [exec swift [file join $::root tools macos window-id.swift] "Device Hub"]
    if {$id eq ""} { error "showcase-shots: no window of Device Hub; open it on the iPhone, zoomed to fit" }
    set tmp [file join $::root zig-out showcase-matte]
    file mkdir $tmp
    set raw [file join $tmp raw.png]
    exec screencapture -x -o -l $id $raw
    # The list of devices on the left and the bars of tools go: 520
    # pixels at the left, 130 at the top, and 150 at the bottom, at the
    # scale 2 of the screen. Then the trim keeps the device.
    set dev [file join $tmp device.png]
    exec magick -quiet $raw -crop +520+130 +repage -crop -0-150 +repage -fuzz 2% -trim +repage $dev
    set clear [file join $tmp clear.png]
    exec magick -quiet $dev -fuzz 6% -fill none \
        -draw "color 0,0 floodfill" -draw "color %\[fx:w-1\],0 floodfill" \
        -draw "color 0,%\[fx:h-1\] floodfill" -draw "color %\[fx:w-1\],%\[fx:h-1\] floodfill" $clear
    set core [file join $tmp core.png]
    exec magick -quiet $clear -alpha extract -morphology Erode Disk:6 $core
    set edge [file join $tmp edge.png]
    exec magick -quiet $dev -fx {clamp((1-min(min(r,g),b))/(1-44/255))} -colorspace gray $edge
    lassign [exec magick identify -format "%w %h" $dev] w h
    set rim [file join $tmp rim.png]
    exec magick -quiet -size ${w}x$h xc:rgb(44,44,44) $edge -alpha off -compose CopyOpacity -composite $rim
    exec magick -quiet $rim -colorspace sRGB -type TrueColorAlpha $clear $core -compose over -composite -type TrueColorAlpha -define png:color-type=6 $file
}

# Makes the picture of a phone 1600 pixels high at most.
proc fit {file} {
    exec magick -quiet $file -resize x1600> -define png:color-type=6 $file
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
        foreach f [concat [found ready-*] [found go-form]] { file delete $f }
        exec xcrun simctl launch $udid org.ztk.showcase
        foreach part {list form} {
            await "the $part of iOS" "llength \[found ready-$part\]"
            set out [file join $shots showcase-ios-$part-$scheme.png]
            deviceWindow $out
            fit $out
            puts "ios $part $scheme: [file size $out] bytes"
            if {$part eq "list"} { close [open [file join $at go-form] w] }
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
        catch {onApp rm -f files/app/ready-list files/app/ready-form files/app/go-form}
        exec {*}$adb shell am start -W -n org.ztk.showcase/android.app.NativeActivity
        foreach part {list form} {
            await "the $part of Android" "expr {!\[catch {onApp ls files/app/ready-$part}\]}"
            set out [file join $shots showcase-android-$part-$scheme.png]
            exec {*}$adb exec-out screencap -p > $out
            pixelFrame $out
            fit $out
            puts "android $part $scheme: [file size $out] bytes"
            if {$part eq "list"} { onApp touch files/app/go-form }
        }
        exec {*}$adb shell am force-stop org.ztk.showcase
    }
    exec {*}$adb shell cmd uimode night no
}
