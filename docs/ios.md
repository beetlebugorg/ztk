# On iOS

ztk runs a Tcl and Tk script as an iPhone app, on iOS 18 and later. `ztk bundle` writes the app from the script on a Mac, with no Xcode project: the app is the script and the ztk program for iOS. On a Mac, `ztk --ios main.tcl` runs the script in the iOS Simulator.

This page goes from a script to an app. The parts that a script sees on each phone (touch, the life of the app, the insets, the soft keyboard) are on [On phones](mobile.md).

All the runs behind this page were in the iOS Simulator (iPhone 18 Pro, iOS 27, Xcode 27 on a Mac with Apple silicon), and none on an iPhone. A build for a device is signed and checked with `codesign`, but no app of ztk has run on a device yet: [What a phone must check](#what-a-phone-must-check) lists what a person with an iPhone must try.

## What you need

| To | You need |
|---|---|
| Build ztk and its iOS runtime | A Mac, Zig 0.17.0, and Xcode for the iOS SDK |
| Run a script in the Simulator | Xcode with an iOS Simulator runtime |
| Make an app for an iPhone | An Apple Development certificate in the keychain, and a development provisioning profile whose app ID matches the id of the app |
| Install it on an iPhone | The iPhone, with Developer Mode on, connected to the Mac |

### What needs a Mac

| Step | A Mac | Linux or Windows |
|---|---|---|
| Build the ztk program for iOS (`zig build runtimes -Druntime-targets=...`) | yes, with Xcode for the iOS SDK | no: the build needs the iOS SDK |
| `ztk --ios`, the Simulator | yes, with Xcode | no |
| `ztk bundle -o Name.app --target aarch64-ios-simulator` or `aarch64-ios` | yes, signed ad hoc or with an identity | the app folder, with a program built on a Mac (`--runner`), and no signature: `codesign` runs only on macOS. Not tested. |
| `ztk bundle -o Name.ipa` | yes | no: the command fails, because the .ipa needs `codesign` |
| An install on an iPhone | yes, with Xcode | no |

## 1. Write the script

A script for an iPhone is a Tk script, the same as for Android ([On Android](android.md)). It can ask whether the screen is a touch screen, and keep its widgets out of the bars of the system with `tk insets`:

```tcl
label .l -text "Hello"
button .b -text "Tap me" -command {.l configure -text "Tapped"}
entry .e
pack .l .b .e -padx 20 -pady 10
bind . <<Insets>> {
    set i [tk insets .]
    . configure -padx [dict get $i left] -pady [dict get $i top]
}
```

The same script runs on a desktop with `ztk main.tcl`: the fast way to try it.

## 2. Build the runtime

The runtime is the `ztk` program for each target, in `zig-out/lib/ztk/runtime/TARGET/`. The build needs the iOS SDK of Xcode. When `xcode-select` gives the command line tools, set `DEVELOPER_DIR`:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
zig build                                                            # the ztk program of this Mac
zig build runtimes -Druntime-targets=aarch64-ios-simulator           # the Simulator on Apple silicon
zig build runtimes -Druntime-targets=aarch64-ios                     # an iPhone
```

On an Intel Mac the Simulator target is `x86_64-ios-simulator`. The iOS program has no JIT and no `ztcl::vt`.

The iOS SDK gives the stubs of libSystem, libobjc, and the frameworks for `arm64e` only, and the linker of Zig accepts only a stub that names the target of the program, `arm64`. So the build of `aarch64-ios` makes copies of eight stubs with `arm64-ios` added, in `.zig-cache/ios-arm64-sdk/`. The copies come from the Xcode of the Mac at each build, and no file of the SDK is in the repository.

## 3. Run it in the Simulator

`ztk --ios` makes the app, starts a simulator when none runs, installs the app, starts it, and prints the output of the app in the terminal until the app ends:

```sh
zig-out/bin/ztk --ios main.tcl images/
```

```
ztk: org.ztk.run.main runs in the simulator C788CA2A-...; its output follows. Ctrl-C stops the output.
ztk: renderer metal
ztk: org.ztk.run.main ended
```

- The simulator: `--device NAME` (a name or a UDID of `xcrun simctl list devices`), else `ZTK_IOS_SIMULATOR`, else a booted iPhone, else the first iPhone of the newest iOS runtime. `ztk` opens the Simulator app; `ZTK_IOS_NO_OPEN=1` leaves it closed.
- The words after the script are files of the app, as for `ztk bundle`. `--allow` adds capabilities to file, channels, and clock, and `--tcl` gives the Tcl release.
- The app has the id `org.ztk.run.NAME` and stays in the simulator. The exit code of `ztk` is 0 when the app ends: `simctl` does not give the exit code of the app.
- `ztk --ios` runs only the Simulator. For an iPhone, make the app with `ztk bundle` and install it ([5. Install it](#5-install-it-on-an-iphone)).

## 4. Make the app

For the Simulator:

```sh
zig-out/bin/ztk bundle -o Hello.app --target aarch64-ios-simulator --id org.example.hello main.tcl images/
xcrun simctl install booted Hello.app
xcrun simctl launch --console-pty booted org.example.hello
```

For an iPhone, with the identity and the profile of a developer:

```sh
export ZTK_IOS_SIGN_IDENTITY="Apple Development: ..."      # security find-identity -v -p codesigning
export ZTK_IOS_PROFILE=$HOME/Downloads/Hello.mobileprovision
zig-out/bin/ztk bundle -o Hello.app --target aarch64-ios --id org.example.hello main.tcl images/
zig-out/bin/ztk bundle -o Hello.ipa --id org.example.hello main.tcl images/
```

- `--target`: `aarch64-ios-simulator` (or `x86_64-ios-simulator`) for the Simulator, `aarch64-ios` for an iPhone. `-o Name.ipa` is always `aarch64-ios`.
- `--id`: the bundle identifier; the default is `org.ztk.` and the letters of the name. It must match the app ID of the profile, or a profile with an app ID of `TEAM.*`. `--name` gives the name under the icon. The app has the default icon of iOS: `--icon` has no iOS form yet.
- `--ios-identity` and `--ios-profile` give the same as `ZTK_IOS_SIGN_IDENTITY` and `ZTK_IOS_PROFILE`. `ztk bundle` puts the profile in the app as `embedded.mobileprovision`, copies the entitlements of the profile with the identifier of `--id`, and signs the app with `codesign`. With no identity, an app for the Simulator gets an ad hoc signature, and an app for `aarch64-ios` gets one too, with a warning: an iPhone refuses it.
- `-o Name.ipa` writes a zip of `Payload/Name.app`, and it needs the identity and the profile.
- The scripts and files go in the app, and the program copies them to `Library/Application Support/app` of the app at each start: the folder of `tk appdata`, and the root folder of the file commands. The main script runs as with the `ztk` program.
- `--allow` sets the capabilities of the app; the default is `file,channels,clock`. The app asks for no permission of iOS, so it has no location, camera, or microphone.

## 5. Install it on an iPhone

This step has not run with an app of ztk. The tools of Xcode install a signed app on an iPhone that the Mac lists:

```sh
xcrun devicectl list devices
xcrun devicectl device install app --device DEVICE Hello.app
xcrun devicectl device process launch --console --device DEVICE org.example.hello
```

With `--console`, the output of the app comes to the terminal, as with `ztk --ios`. A variable with the prefix `DEVICECTL_CHILD_` goes to the app, such as `DEVICECTL_CHILD_ZTK_STATS=1`.

The iPhone needs Developer Mode on (Settings, Privacy and Security), and it must trust the Mac. When `devicectl` lists the iPhone as unavailable, connect it with a cable, unlock it, accept "Trust This Computer", and open the Devices and Simulators window of Xcode once.

An upload to TestFlight or the App Store needs a distribution certificate and profile, and an icon. ztk has not made such an app yet.

## What works

These parts ran in the Simulator, each with a test of [Tests](#tests):

- Each widget of Tk and ttk, drawn with Metal into a `CAMetalLayer`, at the scale of the screen, with the CPU renderer of ztk as the fallback ([The renderer](#the-renderer)).
- Touch: the first finger is the pointer, so a tap is a click and a drag is a drag, and each finger has its own events ([On phones](mobile.md)).
- The soft keyboard: a focus in an entry or a text widget opens it, and a loss of the focus closes it. Its letters, digits, and other text type into the widget, Delete removes a character, and Return is the key Return. Its height comes to the app as the `keyboard` of `tk insets`.
- The life of the app: `<<AppBackground>>` and `<<AppForeground>>` when another app comes to the front and back, `<<LowMemory>>` at a memory warning. In the background the app draws no frame.
- A turn of the screen, the size of text of Dynamic Type, and the dark mode come to the running app: the window gets the new size and insets, the text of the themes and the named fonts follow the size of text, and the colors follow the dark mode.
- `tk insets` and `<<Insets>>` with the status bar, the Dynamic Island, and the bar of the home gesture, from the safe area of UIKit.
- `wm attributes -orientation` and `-zoom`, `tk touchscreen`, and `tk appdata`.
- The games of the [Toys](toys.md) page with no change: each one fills the screen in landscape and reads taps on its canvas ([On phones](mobile.md#an-example-the-games-of-the-toys-page)).

## Not yet

- A run on an iPhone. The device program builds and signs, and `codesign -v --strict` accepts the apps of the three games, but no app of ztk has run on an iPhone.
- The marked text of an input method (Chinese, Japanese, Korean), a swipe of the keyboard, and the corrections of the keyboard: they need `UITextInput`. Android is in the same state.
- The text system of iOS: the bundled fonts of ztk draw the text.
- An icon from `--icon`, the permissions of iOS, and an upload to TestFlight or the App Store.
- The commands of the system of iOS (location, motion, sound, share, notifications, haptics), which come as `ztcl::ios::` and `ztk::ios::`.

## What a phone must check

These parts ran only in the Simulator. A person with an iPhone installs an app of each game ([On phones](mobile.md#an-example-the-games-of-the-toys-page)) and a script with an entry, and checks:

1. The app installs and starts from its icon, signed with the development certificate.
2. The renderer: a start with `xcrun devicectl device process launch --console --device DEVICE ID` prints the output of the app, with `ztk: renderer metal` and no `renderer cpu`. With `DEVICECTL_CHILD_ZTK_STATS=1` in the environment of that command, the `frames:` lines give the time of the draw; a game should stay under 16 ms.
3. Touch: a tap lands where the finger is, at the edges of the screen and beside the Dynamic Island, and two fingers hold two parts of a game.
4. The soft keyboard: it opens on a tap on an entry, it types letters, digits, and accented letters, Delete and Return work, and the entry stays above the keyboard when the script follows `tk insets`.
5. A turn of the phone by hand, with `wm attributes . -orientation any`: the app draws upright, with no stretch and no black band.
6. Home, the app switcher, the screen off and on, a call, and a return: the app draws again, with no black screen, and iOS does not end it.
7. The size of text and the dark mode of Settings, changed while the app runs.
8. The insets: no widget under the status bar, the Dynamic Island, or the bar of the home gesture, in portrait and in landscape.
9. An iPad: the app lists the iPhone and the iPad as its devices, so check the layout at the size of an iPad, in portrait and landscape.

## The renderer

The backend draws each frame with Metal into a drawable of a `CAMetalLayer`, on the render thread of the window, with the Metal renderer of macOS. When Metal does not start, or a draw fails, the CPU renderer of ztk draws the frame into an image, and the image becomes the contents of a plain `CALayer` above the Metal layer. The output of the app says which renderer draws, and why the CPU renderer draws:

```
ztk: renderer metal
ztk: renderer cpu: ZTK_RENDERER is cpu
```

Two environment variables are for tests. In the Simulator, `simctl launch` passes a variable with the prefix `SIMCTL_CHILD_`, and on an iPhone `devicectl device process launch` passes one with the prefix `DEVICECTL_CHILD_`:

- `ZTK_RENDERER` is `auto` (the default), `cpu`, or `metal`. With `metal`, the line of the CPU path is an error.
- `ZTK_STATS=1` writes the time of the draw on the render thread for each 120 frames, such as `ztk: frames: metal, 120 frames, draw 3.65 ms mean, 5.28 ms most`.

In the Simulator (iPhone 18 Pro, 2622 × 1206 pixels in landscape), the title screen of Lamplighter draws in about 3.7 ms with Metal and 16.5 ms with the CPU renderer. These are times of the Mac: the Simulator draws Metal with the GPU of the Mac, and an iPhone is the measure.

## Tests

| Test | What it checks |
|---|---|
| `tests/ios-sim.sh` | An app with a button: three taps through `ZTK_TEST_TAPS`, with Metal and with the CPU renderer. A canvas in landscape at a zoom of 2: the point of a tap. An entry: the keyboard opens, typed text and Delete through `ZTK_TEST_TEXT`, Return, and the close. `ztk --ios` with a file of the app. |
| `tests/ios-robust.sh` | A turn to landscape and back, the safe areas, the dark mode, the size of text, the background and the foreground, a memory warning, and that the app still runs at the end. It changes the appearance and the size of text of the simulator, and it puts them back to light and large. |

`ZTK_TEST_TAPS` and `ZTK_TEST_TEXT` are hooks of the tests, because `simctl` has no command for a touch or for a key of the soft keyboard. They send their taps and their text through the same methods of the view that UIKit calls.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
tests/ios-sim.sh zig-out/ios-sim.png
tests/ios-robust.sh
```

The state of the backend, part by part, is on the page for developers, `docs/dev/ios.md`.
