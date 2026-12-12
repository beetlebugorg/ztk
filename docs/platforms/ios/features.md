# iOS features

This page shows the parts of iOS that a ztk app reaches: the native views of UIKit, the renderer, the life of the app, the files of the app, and `Info.plist`.

## Native views of UIKit

The classes of `ztk::ios` make the real views of UIKit from a script: a navigation stack with a navigation bar and a back button, screens, labels, images, buttons, switches, sliders, segmented controls, pickers, text fields, and stacks. They follow the dark mode, Dynamic Type, and the safe areas with no script, and VoiceOver reads them. The namespace exists only in an app on iOS, so test it first:

```tcl
if {[namespace exists ztk::ios]} {
    puts "the views of UIKit"
}
```

[`ztk::ios`](../../commands/ios/README.md) has each class, with pictures.

### Photos from the library

[`ztk::ios::photos`](../../commands/ios/photos.md) shows the photo picker of the system. The app needs no permission and no key in its `Info.plist`, because the picker shows the library in a process of iOS and the app gets only the photos and the videos that the user picks. They come as files in the folder `ztk-photos` of the app data:

```tcl
ztk::ios::photos -limit 4 -command {apply {{files} {
    foreach f $files { image create photo -file $f }
}}}
```

### A list with search and reorder

A [list screen](../../commands/ios/listscreen.md) with `-search 1` has a search field, and with `-editing 1` a handle on each row to drag it. The script filters its rows in the method `search`, and moves a row in its data in the method `move`:

| Light | Dark |
|---|---|
| ![A list screen Names with six names, a handle at the end of each row, and the search field at the bottom of the screen](../../site/shots/ios-native-names-light.png) | ![The same list in the dark mode of iOS](../../site/shots/ios-native-names-dark.png) |

```tcl
oo::class create Names {
    superclass ztk::ios::ListScreen
    variable all shown
    constructor {} {
        set all {Ada Alan Grace Linus}
        set shown $all
        next -title Names -search 1 -editing 1
    }
    method rows {section} { llength $shown }
    method cell {section row cell} { $cell configure -text [lindex $shown $row] }
    method search {text} {
        set shown [lsearch -all -inline -nocase -glob $all *$text*]
        my reload
    }
    method movable {section row} { expr {[llength $shown] == [llength $all]} }
    method move {fromSection fromRow toSection toRow} {
        set name [lindex $all $fromRow]
        set all [linsert [lreplace $all $fromRow $fromRow] $toRow $name]
        set shown $all
    }
}
ztk::ios::app root [ztk::ios::NavigationStack new [Names new]]
```

The pictures show [`examples/ios-names.tcl`](../../../examples/ios-names.tcl). On iOS 27 the system puts the search field at the bottom of the screen.

## The dialogs of Tk

`tk_messageBox` shows an alert of iOS, and `tk_chooseColor` shows the color picker of iOS. The script waits for the answer, as on a desktop, so a Tk script needs no change. `-message` is the title of the alert and `-detail` its text, and the button of `-default` is in bold. The color picker has no Cancel: its close button and a swipe down give the color that it shows.

| | Light | Dark |
|---|---|---|
| `tk_messageBox` | ![An alert of iOS over a Tk window Shopping list: Delete the list?, The list leaves this phone., and the buttons Yes and No, with No in bold](../../site/shots/ios-dialog-delete-light.png) | ![The same alert in the dark mode of iOS](../../site/shots/ios-dialog-delete-dark.png) |
| `tk_chooseColor` | ![The color picker of iOS with the title Pen color, a grid of colors, and the blue of the pen](../../site/shots/ios-dialog-color-light.png) | ![The same color picker in the dark mode of iOS](../../site/shots/ios-dialog-color-dark.png) |

The pictures show [`examples/ios-dialogs.tcl`](../../../examples/ios-dialogs.tcl):

```tcl
set answer [tk_messageBox -type yesno -icon question -default no \
    -message "Delete the list?" -detail "The list leaves this phone."]
set color [tk_chooseColor -initialcolor #3b82f6 -title "Pen color"]
```

`tk_getOpenFile` shows the document picker of iOS, with the files of the Files app and the types of `-filetypes`. The app gets a copy of each picked file in a new folder of `ztk-files` of `tk appdata`, with the name of the file, so the file commands read it:

```tcl
set f [tk_getOpenFile -filetypes {{Text .txt} {Markdown .md}}]
if {$f ne ""} {
    set ch [open $f]
    set text [read $ch]
    close $ch
}
```

`tk_getOpenFile -multiple 1` picks more than one file, and gives a list of the copies.

`tk_chooseDirectory` shows the document picker of iOS for a folder. A folder of the Files app is out of the root folder of the file commands, so the app gets a copy of the folder, with its files, its subfolders, and their names, in a new folder of `ztk-files` of `tk appdata`. The command gives the path of the copy:

```tcl
set dir [tk_chooseDirectory -title "Sample pack"]
if {$dir ne ""} {
    foreach f [glob -nocomplain -directory $dir -types f *.wav] {
        puts [file tail $f]
    }
}
```

The copies stay until the script deletes them. A big folder takes time to copy, and the app waits until the copy ends. `tk_getSaveFile` is the dialog that ztk draws: a save of iOS needs the file before it asks for a place. `tk fontchooser` is also the dialog that ztk draws.

## A trackpad and a mouse wheel

A two-finger scroll of a trackpad and a mouse wheel come as `<TouchpadScroll>` with the change in pixels, as a trackpad on macOS gives. A widget with no binding of `<TouchpadScroll>` gets `<MouseWheel>` with 120 for each 100 pixels, so a canvas, a text, or a list scrolls by the bindings of Tk. This works on an iPad with a trackpad or a mouse, and with the trackpad of the Mac in the iOS Simulator. A finger on the screen stays a touch.

## The clipboard and links

`clipboard` and the copy and paste of the text widgets use the clipboard of iOS. When another app put text on the clipboard, `clipboard get` reads it, and iOS can show its prompt "Allow Paste" first, as for each app that reads the clipboard in code. The text that the app put there itself reads with no prompt.

`ztcl::open` opens a link: an `http` or `https` URL in Safari or in the app of the link, and a `mailto` URL in Mail. It needs the capability `launch` of the app (`ztk bundle --allow launch`). iOS has no default app for a file, so `ztcl::open` of a file is an error.

```tcl
ztcl::open https://example.com
```

## Location and motion

`ztcl::location` gives the position from CoreLocation, and `ztcl::motion` the accelerometer, the gyroscope, and the rotation from CoreMotion, and the heading of the compass from CoreLocation. They need the capabilities `location` and `sensors` of the app (`ztk bundle --allow location,sensors,event`).

- The position needs the permission of the user. iOS shows its dialog at the first `request`, `get`, or `watch`, with the text of the key `NSLocationWhenInUseUsageDescription`, which the app gives with `--ios-plist`. With no permission, the script gets `{error denied}`.
- A watch of the position stops when the app leaves the foreground: the app has no permission in the background.
- The motion sensors and the heading need no permission. The Simulator has none of them, so `ztcl::motion has` gives 0 there. `simctl location` sets the position of the Simulator.

```tcl
ztcl::location get -accuracy balanced -timeout 10000 -command {apply {d {
    if {![dict exists $d error]} {
        .where configure -text [format "%.4f, %.4f" [dict get $d latitude] [dict get $d longitude]]
    }
}}}
if {[ztcl::motion has accelerometer]} {
    ztcl::motion watch accelerometer -interval 50 -command tilt
}
```

## Battery, network, and haptics

`ztcl::device` gives the battery, the network state, haptics, and vibration. It needs the capability `device` of the app (`ztk bundle --allow device`), and a watch needs the event loop too (`--allow device,event`).

- `ztcl::device battery` gives the level in steps of 5%, as iOS has it. The Simulator has no battery, so it gives `level -1 state unknown`.
- `ztcl::device network` comes from `nw_path_monitor`: `metered` is a network that costs, such as cellular or a personal hotspot, and `constrained` is Low Data Mode.
- `ztcl::device haptic` plays the feedback of UIKit. The Simulator gives no error and plays no feedback.
- `ztcl::device vibrate` plays a pattern of Core Haptics. A device with no haptic hardware, such as an iPad, and the Simulator give the error `unavailable`.

```tcl
ztcl::device haptic success
ztcl::device watch network -command {apply {d {
    .status configure -text [expr {[dict get $d connected] ? "online" : "offline"}]
}}}
```

## Sound

`ztcl::audio configure -device default` plays the audio engine of ztcl on the output of CoreAudio (RemoteIO), with the capability `audio` (`--allow audio`). By default iOS stops the sound when the app goes to the background. For sound that goes on in the background, give `--background audio` to `ztk bundle`, or `targets {ios {background audio}}` in `ztcl.project`: `Info.plist` then gets `UIBackgroundModes` `audio`. It needs `--allow audio`. App Review rejects the key for an app that plays no sound in the background, so add it only for such an app.

`tests/ios-audio.sh` plays a quiet sine in an app in the Simulator, and checks the position of the engine and the key of `Info.plist`.

## The device APIs in a WebAssembly module

The guides of the commands, with examples: [`ztcl::device`](https://beetlebug.org/ztcl/modules/device/), [`ztcl::location`](https://beetlebug.org/ztcl/modules/location/), [`ztcl::motion`](https://beetlebug.org/ztcl/modules/motion/), and [`ztcl::audio`](https://beetlebug.org/ztcl/modules/audio/).

A WebAssembly module of `ztk::wasm::run` gets the same APIs as imports: the package `ztcl:device`, with the families `info`, `location`, `motion`, and `audio` ([the device APIs for WebAssembly](https://beetlebug.org/ztcl/modules/wasm-device/)). The app gives the module each family that it imports and that the app has the capability of, and the readings come to the export `app_event` with the events of the widgets.

## VoiceOver

VoiceOver reads the Tk widgets of an app, and a double tap does the action of a widget:

| Widget | VoiceOver reads | A double tap |
|---|---|---|
| A label | Its text | No action |
| A button | Its text, and "button" | Presses the button |
| A check button, a radio button | Its text, and its state | Changes the state |
| An entry, a spinbox, a combobox | Its text; the text of an entry with `-show` stays silent | No action |
| A widget with `-state disabled` | It, and "dimmed" | No action |

VoiceOver goes through the widgets in the order of the widget tree, follows the keyboard focus of Tk, and reads the screen again after a change of the widgets. A button with an image and no text has no name for VoiceOver, so give it a `-text`. A [native view](../../commands/ios/README.md) has the full support of UIKit.

## The renderer

Metal draws each frame into a `CAMetalLayer`. When Metal does not start, or a draw fails, the CPU renderer of ztk draws the frame. The output of the app gives the renderer, and the cause of the CPU path:

```
ztk: renderer metal
ztk: renderer cpu: ZTK_RENDERER is cpu
```

| Variable of the app | What it does |
|---|---|
| `ZTK_RENDERER` | `auto` (the default), `cpu`, or `metal`. With `metal`, the line of the CPU path is an error. |
| `ZTK_STATS=1` | Writes the time of the draw for each 120 frames, such as `ztk: frames: metal, 120 frames, draw 3.65 ms mean, 5.28 ms most`. |

Give a variable with the prefix `SIMCTL_CHILD_` or `DEVICECTL_CHILD_` ([See the output](develop.md#see-the-output)).

## The life of the app

iOS can stop an app that is not in front. ztk sends `<<AppBackground>>`, `<<AppForeground>>`, `<<LowMemory>>`, and `<<AppTerminate>>` to `.`. Save the state of the app at `<<AppBackground>>`:

```tcl
bind . <<AppBackground>> save_state
proc save_state {} {puts "save the state"}
```

[The life of the app](../phones.md#the-life-of-the-app) has each event and a full example.

The screen dims and locks after some time with no touch. To keep the screen on while a view shows, set [`ztk::ios::app configure -keepawake 1`](../../commands/ios/app.md#arguments). Set it back to `0` when the view closes.

## Files

The app folder of iOS is read-only. At each start, the app copies the scripts and files of `ztk bundle` to `Library/Application Support/app` of the container of the app. That folder is:

- the folder of `tk appdata`,
- the root folder of the file commands,
- the folder of the main script.

The file commands reach no folder out of it. Save data in a file with a name of its own, because the next start copies the files of the app again.

The Files app does not show that folder. For files that the user sees, such as a library to back up or a pack of samples to copy in, bundle the app with `--documents`:

```sh
ztk bundle -o Pocket.ipa --target aarch64-ios --documents main.tcl
```

With `--documents`:

- The Info.plist has `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace`, so the Files app shows the folder `Documents` of the app (On My iPhone, then the name of the app).
- The root folder of the file commands is the container of the app. The current folder at the start is the folder of the app, so a relative path and `tk appdata` work as before. `tk appdata` gives `/Library/Application Support/app`.
- `tk documents` gives `/Documents`, the folder that the Files app shows.
- A file of a type of `--file-type` opens in place: the app gets the path of the file in its folder, not a copy in `Documents/Inbox`.

With no `--documents`, `tk documents` gives an empty string, because the file commands cannot reach the folder.

```tcl
set dir [tk documents]
if {$dir ne ""} {
    set f [open [file join $dir presets.json] w]
    puts $f {{"tempo": 120}}
    close $f
}
```

## Services of the local network

[`ztcl::device services`](https://beetlebug.org/ztcl/modules/device/) finds the servers of the local network with DNS-SD (Bonjour), with `dns_sd` of iOS. Give each type that the app browses with `--bonjour`, and the capability `device`:

```sh
ztk bundle -o Pocket.ipa --target aarch64-ios --allow device,event,socket --net any --bonjour _stemstudio._tcp main.tcl
```

```tcl
set h [ztcl::device services browse _stemstudio._tcp -command found]
proc found {d} {
    if {[dict exists $d found]} {
        ztcl::device services resolve [dict get $d found] _stemstudio._tcp -command connect
    }
}
proc connect {d} {
    if {[dict exists $d resolved]} {
        set s [socket [dict get $d host] [dict get $d port]]
    }
}
```

`--bonjour` writes `NSBonjourServices` with the types and `NSLocalNetworkUsageDescription` with a plain text. Give your own text with `--ios-plist`. The first browse asks the user for the local network; a denial gives `{error {the user denied the local network}}`. The script may browse only the types of `--bonjour`: another type is the error `ZTCL DEVICE DENIED`.

In the iOS Simulator, the app is a process of the Mac, so the Local Network permission of macOS applies, not the one of iOS. The Mac asks "Allow "NAME" to find devices on local networks?" at the first browse. Until someone answers it, a browse gets no event, and each new launch of the app adds one more dialog. Click Allow on the Mac once; the browse then finds the services of the Mac and of its network. System Settings > Privacy & Security > Local Network of the Mac lists the app after the answer.

To try it, advertise a service on the Mac and browse it from the app:

```sh
dns-sd -R Test _stemstudio._tcp local 8080
ztk bundle -o Pocket.app --target aarch64-ios-simulator --allow device,event --bonjour _stemstudio._tcp main.tcl
```

## Screenshots

[`ztcl::screen capture`](https://beetlebug.org/ztcl/modules/screen/) takes a picture of the screen of the app, as `ztk::snapshot .` gives it: the widgets of Tk, and the native views of `ztk::ios` when a native screen shows. It needs the capability `screen` and the option `-command`. The script gets a dict: `result` with the PNG or its path, or `error` and `code`.

```sh
ztk bundle -o Pocket.ipa --target aarch64-ios --allow screen,event main.tcl
```

```tcl
ztcl::screen capture -data -command shot
proc shot {d} {
    if {[dict exists $d result]} {
        binary scan [dict get $d result] @16IuIu w h
        puts "a picture of $w by $h pixels"
    }
}
```

The size is the screen in pixels of the device. `-region` crops it, and `-file PATH` writes it with the capability `file`. iOS gives no picture of the system or of another app: `-display`, `-window`, and `-interactive` give the code `ZTCL SCREEN UNSUPPORTED`, and so does a capture with no `-command`. The picture asks the user for nothing.

## Info.plist and permissions

`ztk bundle` writes an `Info.plist` with:

| Key | Value |
|---|---|
| The name, the identifier, the version | From `-o` or `--name`, `--id`, and `--version`. |
| The minimum iOS version | 18.0. |
| The devices | The iPhone and the iPad. |
| The orientations | All four, and full screen on an iPad. |
| The launch screen | An empty launch screen. |
| The icon | From `--icon`. |

`--ios-plist FILE` adds keys of the app from a plist in XML, such as the text that iOS shows when the app asks for a permission. A key that `ztk bundle` writes itself gives an error.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>NSCameraUsageDescription</key>
    <string>Scan the code of a plant.</string>
</dict>
</plist>
```

```sh
zig-out/bin/ztk bundle -o Plants.app --target aarch64-ios --ios-plist extra.plist main.tcl
```

## The privacy manifest

Each app has a privacy manifest, `PrivacyInfo.xcprivacy`, which the App Store needs. The default manifest declares no tracking and no collected data, and one API with a reason: the file timestamps that the file commands read in the container of the app (reason `C617.1`). An app that collects data, or reads the files that the user picks, gives its own manifest with `--ios-privacy FILE`.

## The games of the Toys page

The three games of the [Games](../../toys.md) page run on a phone through a host script ([An example: the games](../phones.md#an-example-the-games-of-the-toys-page)):

```sh
ztk --ios docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl \
    docs/toys/native/toyhost.tcl
```

<!-- figure: ios-toy-lamplighter | Lamplighter on an iPhone in landscape: a street at dusk with the title and the hints | Lamplighter in the iOS Simulator. -->

<!-- figure: ios-toy-skatepond | Skate Pond on an iPhone in portrait: the frozen pond with the title and the level | Skate Pond keeps the screen in portrait. -->

<!-- figure: ios-toy-tinmoon | Tin Moon on an iPhone in landscape: a balloon under the moon with the heat slider | Tin Moon in landscape. -->

The next page, [Limits](limits.md), lists what does not work on iOS.
