# On iOS

ztk runs a Tcl and Tk script as an app on an iPhone or an iPad, with iOS 18 or later. The app fills the screen, Metal draws it, and each widget works by touch. `ztk --ios` runs a script in the iOS Simulator, and `ztk bundle` writes the app with no Xcode project.

The parts that are the same on each phone are on [On phones](mobile.md): touch, the soft keyboard, the insets, the size of text, the dark mode, the life of the app, and `tk appdata`.

The pictures on this page show [`examples/phone-gallery.tcl`](../examples/phone-gallery.tcl), a script of about 100 lines with the common widgets of ztk, in the iOS Simulator on an iPhone 18 Pro. Copy it as a start for an app. These commands run it:

```sh
zig-out/bin/ztk --ios examples/phone-gallery.tcl
xcrun simctl ui booted appearance dark
```

| Light | Dark |
|---|---|
| ![The widget gallery on an iPhone in portrait, light: buttons, an entry, check and radio buttons, a listbox, a notebook, a menubutton, a scale over a progressbar, and a text widget](site/shots/ios-gallery-light.png) | ![The same gallery in the dark mode of iOS](site/shots/ios-gallery-dark.png) |

The widgets stay below the status bar and above the bar of the home gesture through `tk insets`. The second command turns on the dark mode of the Simulator, and the theme follows it while the app runs.

## What you need

| To | You need |
|---|---|
| Build ztk and its iOS runtime | A Mac, Zig 0.17.0, and Xcode for the iOS SDK |
| Run a script in the Simulator | Xcode with an iOS Simulator runtime |
| Make an app for an iPhone or an iPad | An Apple Development certificate in the keychain, and a development provisioning profile with an app ID that matches the id of the app |
| Install the app on a device | The device, with Developer Mode on, connected to the Mac |

Each step on this page needs a Mac. The build of the iOS runtime needs the iOS SDK, the Simulator needs Xcode, and the signature of an app needs `codesign` of macOS.

## Build the runtime

The runtime is the `ztk` program of each iOS target, in `zig-out/lib/ztk/runtime/TARGET/`. When `xcode-select` gives the command line tools and not Xcode, set `DEVELOPER_DIR`:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
# The ztk program of this Mac:
zig build
# The Simulator on Apple silicon:
zig build runtimes -Druntime-targets=aarch64-ios-simulator
# An iPhone or an iPad:
zig build runtimes -Druntime-targets=aarch64-ios
```

On an Intel Mac the Simulator target is `x86_64-ios-simulator`.

## Run a script in the Simulator

`ztk --ios` makes the app, starts a simulator when none runs, installs the app, starts it, and prints the output of the app in the terminal until the app ends:

```sh
zig-out/bin/ztk --ios main.tcl images/
```

```
ztk: org.ztk.run.main runs in the simulator C788CA2A-...; its output follows. Ctrl-C stops the output.
ztk: renderer metal
ztk: org.ztk.run.main ended
```

- `--device NAME` selects the simulator: a name or a UDID of `xcrun simctl list devices`. With no `--device`, `ztk` uses `ZTK_IOS_SIMULATOR`, else a booted iPhone, else the first iPhone of the newest iOS runtime.
- `ztk` opens the Simulator app. Set `ZTK_IOS_NO_OPEN=1` to keep it closed.
- The words after the script are files and folders of the app, as for `ztk bundle`. `--allow` adds capabilities to `file`, `channels`, and `clock`, and `--tcl` selects the Tcl release.
- The app has the id `org.ztk.run.NAME` and stays in the simulator. The exit code of `ztk` is 0 when the app ends, because `simctl` does not give the exit code of the app.
- `ztk --ios` runs only the Simulator. For a device, make the app with `ztk bundle` and install it.

## Make the app

For the Simulator:

```sh
zig-out/bin/ztk bundle -o Hello.app --target aarch64-ios-simulator \
    --id org.example.hello main.tcl images/
xcrun simctl install booted Hello.app
xcrun simctl launch --console-pty booted org.example.hello
```

For an iPhone or an iPad, with the identity and the profile of a developer:

```sh
# The names of the identities: security find-identity -v -p codesigning
export ZTK_IOS_SIGN_IDENTITY="Apple Development: ..."
export ZTK_IOS_PROFILE=$HOME/Downloads/Hello.mobileprovision
zig-out/bin/ztk bundle -o Hello.app --target aarch64-ios \
    --id org.example.hello main.tcl images/
zig-out/bin/ztk bundle -o Hello.ipa --id org.example.hello main.tcl images/
```

| Option | What it does |
|---|---|
| `-o Name.app` | Writes an app folder. |
| `-o Name.ipa` | Writes a zip of `Payload/Name.app` for the target `aarch64-ios`. It needs the identity and the profile. |
| `--target T` | `aarch64-ios-simulator` or `x86_64-ios-simulator` for the Simulator, and `aarch64-ios` for a device. |
| `--id ID` | The bundle identifier. The default is `org.ztk.` and the letters of the name. It must match the app ID of the profile, or the profile must have an app ID of `TEAM.*`. |
| `--name NAME` | The name under the icon. The default is the name of `-o`. |
| `--version V` | The version of the app. The default is 1.0. |
| `--ios-identity ID` | The signing identity, as `codesign` names it. The default is `ZTK_IOS_SIGN_IDENTITY`. |
| `--ios-profile FILE` | The provisioning profile. The default is `ZTK_IOS_PROFILE`. |
| `--allow CAPS` | The capabilities of the app. The default is `file,channels,clock`. |
| `--tcl 8.6\|9.1` | The Tcl and Tk release of the app. The default is 9.1. |

With an identity and a profile, `ztk bundle` puts the profile in the app as `embedded.mobileprovision`, gives the app the entitlements of the profile with the identifier of `--id`, and signs the app with `codesign`. With no identity, the app gets an ad hoc signature. The Simulator accepts an ad hoc signature, and a device refuses it. For `aarch64-ios`, `ztk bundle` then prints a warning.

## Install the app on a device

The tools of Xcode install a signed app on a device that the Mac lists:

```sh
xcrun devicectl list devices
xcrun devicectl device install app --device DEVICE Hello.app
xcrun devicectl device process launch --console \
    --device DEVICE org.example.hello
```

The device needs Developer Mode on (Settings, Privacy and Security), and it must trust the Mac. When `devicectl` lists the device as unavailable, do these steps:

1. Connect the device with a cable.
2. Unlock the device, and accept "Trust This Computer".
3. Open the Devices and Simulators window of Xcode one time.

## See the output of the script

`puts` and the errors of the script go to the output of the app. `ztk --ios`, `simctl launch --console-pty`, and `devicectl device process launch --console` show it in the terminal. To give the app an environment variable, add the prefix `SIMCTL_CHILD_` for `simctl` or `DEVICECTL_CHILD_` for `devicectl`, as in `DEVICECTL_CHILD_ZTK_STATS=1`.

## The parts of iOS

### The renderer

Metal draws each frame into a `CAMetalLayer`. When Metal does not start, or a draw fails, the CPU renderer of ztk draws the frame. The output of the app gives the renderer, and the cause of the CPU path:

```
ztk: renderer metal
ztk: renderer cpu: ZTK_RENDERER is cpu
```

Two environment variables of the app change the renderer:

- `ZTK_RENDERER` is `auto` (the default), `cpu`, or `metal`. With `metal`, the line of the CPU path is an error.
- `ZTK_STATS=1` writes the time of the draw for each 120 frames, such as `ztk: frames: metal, 120 frames, draw 3.65 ms mean, 5.28 ms most`.

### The soft keyboard

The keyboard types its text into the widget, also accented letters and the letters of other scripts. Its Delete key is the key `BackSpace`, and Return is the key `Return`. The height of the keyboard is the `keyboard` value of `tk insets`.

| The keyboard | A menu |
|---|---|
| ![The gallery after a tap on its entry: the entry has the focus, and the keyboard of iOS covers the lower part of the screen](site/shots/ios-gallery-keyboard.png) | ![The gallery after a tap on its menubutton: the menu of fruit opens below the button](site/shots/ios-gallery-menu.png) |

On the left, a tap on the entry of the gallery opened the keyboard. The gallery moves its bottom edge above the keyboard with the `keyboard` value of `tk insets`, so the entry stays in view. On the right, a tap on the menubutton opened its menu.

### The screen

The app runs on an iPhone and on an iPad, in the four orientations, and on an iPad it fills the screen. `tk insets` has the status bar, the Dynamic Island, and the bar of the home gesture, from the safe area of iOS. The size of text of Dynamic Type scales the named fonts ([The size of text](mobile.md#the-size-of-text)).

In landscape the Dynamic Island is at a side of the screen. `tk insets` gives it as the `left` or the `right` value, and the gallery keeps its widgets clear of it. When the window is wider than it is tall, the gallery puts its two groups of widgets side by side. These pictures show the gallery with one more line at the end of the script, `wm attributes . -orientation landscape`:

![The gallery on an iPhone in landscape, light: the buttons, the entry, the check and radio buttons, and the listbox on the left, the notebook, the menubutton, the scale, the progressbar, and the text widget on the right](site/shots/ios-gallery-landscape-light.png)

![The same gallery in landscape, dark](site/shots/ios-gallery-landscape-dark.png)

On an iPad the window is 1032 points wide in portrait, and the gallery uses two columns there too. The command selects the simulator with `--device`:

```sh
zig-out/bin/ztk --ios --device "iPad Pro 13-inch (M5)" examples/phone-gallery.tcl
```

| Light | Dark |
|---|---|
| ![The gallery on an iPad in portrait, light, in two columns](site/shots/ios-gallery-ipad-light.png) | ![The gallery on an iPad in portrait, dark](site/shots/ios-gallery-ipad-dark.png) |

### Files

The app folder of iOS is read-only. At each start, the app copies the scripts and files of `ztk bundle` to `Library/Application Support/app` of the container of the app. That folder is the folder of `tk appdata`, the root folder of the file commands, and the folder of the main script. The file commands reach no folder out of it.

### Info.plist and permissions

`ztk bundle` writes an `Info.plist` with the name, the identifier, the version, the minimum iOS version 18.0, the iPhone and the iPad as devices, the four orientations, full screen on an iPad, and an empty launch screen. The app asks for no permission of iOS, so it has no camera, microphone, or location. `ztk bundle` has no option to add an entry to `Info.plist`.

### Text

The bundled fonts of ztk draw the text. `TkDefaultFont` is Inter, and `TkFixedFont` is JetBrains Mono.

## Limits

- `--icon` has no iOS form. The app has the default icon of iOS.
- `ztk bundle` writes a development app. An app for TestFlight or the App Store needs a distribution certificate, a distribution profile, and an icon.
- The marked text of an input method (Chinese, Japanese, Korean), a swipe on the keyboard, and the corrections of the keyboard do not work.
- The text system of iOS does not draw the text, so the fonts of the system are not available.
- Native APIs of iOS, such as the location, the motion sensors, and notifications, are not available yet.
- The limits of touch on each phone are in [On phones](mobile.md#limits).
