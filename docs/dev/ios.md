# iOS

The UIKit backend (`src/platform/ios/uikit.zig`, ztk#306) runs the `ztk` program in the iOS Simulator. The goal is one command: `ztk bundle --target aarch64-ios` writes the .ipa of a Tcl and Tk app, and `ztk app.tcl` on a Mac can start the app in the simulator. This page has the state and the steps.

## Build and run

The build needs Xcode for the iOS SDK. When `xcode-select` points to the command line tools, set `DEVELOPER_DIR`:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
zig build
zig build runtimes -Druntime-targets=aarch64-ios-simulator
zig-out/bin/ztk bundle -o Snake.app --target aarch64-ios-simulator snake.tcl
xcrun simctl install booted Snake.app
xcrun simctl launch booted org.ztk.Snake
```

`zig build runtimes` builds the iOS targets (`aarch64-ios`, `aarch64-ios-simulator`, `x86_64-ios-simulator`) only when `-Druntime-targets` names them, because they need the iOS SDK. `ztk bundle -o Name.app --target T` with an iOS target writes a flat app folder: the program `Name`, `Info.plist`, `ztk.conf`, and the scripts and files in `app/`. On macOS, `codesign` signs it ad hoc, which the simulator accepts. At the start, the program reads `ztk.conf` next to it and runs the main script with `app/` as its root folder.

`tests/ios-sim.sh` does these steps for `tests/ios/main.tcl`, installs the app in the first iPhone simulator, starts it, waits for the line `ztk-ios: ready` of the script, taps its button three times through `ZTK_TEST_TAPS`, waits for the count of 3, and saves a screenshot. The `test-ios` job of CI runs it.

`tests/ios-ime.sh` checks the text input of the soft keyboard (`src/platform/ios/textinput.zig`) in an entry and in a text widget of `tests/ios/ime.tcl`: typed text, a replace of autocorrect, a new line, and the marked text of an input method with its commit. `ZTK_TEST_TEXT` calls the methods of `UITextInput` that the keyboard calls, because `simctl` has no command for a touch on the keys; a swipe word on the keys is not tested. After the edits, the rectangle of `firstRectForRange:`, where the keyboard shows its candidates, must be the insert cursor of the widget (`textCaret` of the core).

`tests/ios-webview.sh` runs the contract of `ztk::webview` (`tests/webview/contract.tcl`) and its input checks (`tests/webview/input.tcl`) in the Simulator, each as an app of `ztk bundle --allow webview`. The engine is `src/webview/wk.zig`; the input goes to the page through `src/webview/input.js`, and the input checks drive it with `ztk::inject`. `tests/ios/webview-keys.tcl` then checks the soft keyboard for a field of the page with `ZTK_TEST_TAPS` and `ZTK_TEST_TEXT`; the part `<RESPONDER>` of `ZTK_TEST_TEXT` prints whether the view of ztk is the first responder.

## A device

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
zig build runtimes -Druntime-targets=aarch64-ios
export ZTK_IOS_SIGN_IDENTITY=...   # an identity of `security find-identity -v -p codesigning`
export ZTK_IOS_PROFILE=...         # a development profile (.mobileprovision) whose app ID matches --id
zig-out/bin/ztk bundle -o Snake.ipa --id org.ztk.snake snake.tcl
zig-out/bin/ztk bundle -o Snake.app --target aarch64-ios --id org.ztk.snake snake.tcl
xcrun devicectl device install app --device DEVICE Snake.app
```

`--ios-identity` and `--ios-profile` give the same as the two variables. `ztk bundle` puts the profile in the app as `embedded.mobileprovision`, copies the entitlements of the profile with the application identifier of `--id` (a profile of `TEAM.*` matches each identifier), and signs the app with `codesign`. `-o Name.ipa` writes a zip of `Payload/Name.app`. With no identity, an app of `aarch64-ios` gets an ad hoc signature, which a device refuses.

The iOS 27 SDK gives the stubs (`.tbd`) of libSystem, libobjc, and the frameworks for `arm64e` only. The linker of Zig accepts only a stub that names the target of the program, `arm64`. So the build of `aarch64-ios` makes copies of those eight stubs with `arm64-ios` added to their targets in `.zig-cache/ios-arm64-sdk/`, with a `libc.txt` that points to them. The copies are made from the SDK of the Xcode of the build computer, at each configure, and no file of the SDK is in the repository. The simulator build does not need them.

## What needs a Mac

| Step | A Mac | Linux or Windows |
|---|---|---|
| Build the ztk program for iOS (`zig build runtimes -Druntime-targets=...`) | yes, with Xcode for the iOS SDK | no: the build needs the iOS SDK |
| `ztk bundle -o Name.app --target aarch64-ios-simulator` or `aarch64-ios` | yes, signed ad hoc or with an identity | the app folder, with a program built on a Mac (`--runner`), and no signature: `codesign` runs only on macOS. Not tested. |
| `ztk bundle -o Name.ipa` | yes | no: it fails, because the .ipa needs `codesign` |
| The Simulator, and an install on a device | yes, with Xcode | no |

## Run a script in the Simulator

On a Mac with Xcode, `ztk --ios [--device NAME] main.tcl [files]` runs the script as an iOS app in the iOS Simulator, in the shape of `ztk --android` ([On Android](../android.md)):

```sh
zig build runtimes -Druntime-targets=aarch64-ios-simulator   # once, with DEVELOPER_DIR set
zig-out/bin/ztk --ios app.tcl
```

- The app has the script as its main script and the files after it, as `ztk bundle` has them. `--allow` and `--tcl` go to the app as for `ztk bundle`.
- The app has the id `org.ztk.run.NAME`, for the name of the script, and it goes to `$TMPDIR/ztk-ios/NAME.app`.
- The simulator is the one of `--device` (a name or a UDID), else the one of `ZTK_IOS_SIMULATOR`, else a booted iPhone, else the first iPhone of the newest iOS runtime, which `ztk` boots. `ztk` opens the Simulator app; `ZTK_IOS_NO_OPEN=1` leaves it closed.
- The output of the script comes to the terminal until the app ends. The exit code is 0 when the app ends, and 1 for an error of `ztk` or of `simctl`: `simctl` does not give the exit code of the app.
- When `DEVELOPER_DIR` is not set and `xcode-select` gives the command line tools, the `simctl` commands get the developer folder of `/Applications/Xcode.app`.
- A device is not yet a target of `--ios`.

## How it starts

The start code of Zig 0.17 makes a `std.Io.Threaded` for `main(init)`, and `Threaded` does not compile for iOS. On iOS, the parameter of `main` is `std.process.Init.Minimal`, and `uikit.run` starts `UIApplicationMain`. When the first scene connects, the scene delegate runs the body of the program from the run loop, with the `Io` of `ztcl.procio` (libc). The body ends the process with its exit code.

## The renderer

The backend draws with Metal: the render thread of the window draws each frame into a drawable of a `CAMetalLayer`, with the Metal renderer of macOS. When Metal does not start, or a draw fails, the CPU renderer of ztk draws the frame into an image, and the image becomes the contents of a plain `CALayer` above the Metal layer. The log on stderr says which renderer draws, and why the CPU renderer draws.

Two environment variables are for tests. In the Simulator, `simctl launch` passes a variable with the prefix `SIMCTL_CHILD_`:

- `ZTK_RENDERER` is `auto` (the default), `cpu`, or `metal`. With `metal`, the log line of the CPU path is an error.
- `ZTK_STATS=1` writes the time of the draw on the render thread for each 120 frames: the mean and the most.

The time of the draw of Lamplighter (`docs/toys/native/lamplighter.tcl`), the animated title screen, in the iPhone 18 Pro Simulator (2622 × 1206 pixels, landscape) on a Mac with Apple silicon, for 1,320 frames of each renderer:

| Renderer | Mean | Most, after the first 120 frames |
|---|---|---|
| Metal | 3.6 to 3.8 ms | 5.3 ms |
| CPU | 16.3 to 16.7 ms | 20.2 ms |

These times are times of the Mac. The Simulator draws Metal with the GPU of the Mac, and the CPU renderer runs on the CPU of the Mac. A device has no measurement yet.

## The state

| Part | State |
|---|---|
| A window that fills the scene, drawn with Metal | done |
| The CPU renderer as the fallback of Metal, `ZTK_RENDERER`, `ZTK_STATS` | done ([The renderer](#the-renderer)) |
| The frame clock (`CADisplayLink`) | done |
| Each finger as a `touch` event, and the first finger as button 1 in the core | done. `tests/ios-sim.sh` taps a button three times through `ZTK_TEST_TAPS`, because `simctl` has no command for a touch. |
| The scene states as `lifecycle` events | done. `tests/ios-robust.sh` brings the Settings app to the front and back, and checks `<<AppBackground>>` and `<<AppForeground>>`. |
| The safe area as `insets` events (`tk insets`), and the size after each turn | done. `tests/ios-robust.sh` turns the app to landscape and back to portrait, and checks the size and the insets after each turn. |
| The font scale of Dynamic Type, at the start and at each change | done. A `font-size` of a theme in px or pt grows with it. `tests/ios-robust.sh` sets the size of text of the simulator to `extra-extra-large` and checks that a label grows. |
| The light or dark appearance, at the start and at each change | done. `tests/ios-robust.sh` checks `ztk::style scheme` after `simctl ui appearance dark`. |
| No draws in the background | done |
| A memory warning as `<<LowMemory>>` | done. `tests/ios-robust.sh` writes the file of `SIMULATOR_MEMORY_WARNINGS`, which libdispatch of the simulator watches, and the app must still run at the end. |
| The soft keyboard and typed text (`UIKeyInput`), and the keyboard as the `keyboard` inset | done. The keyboard opens when a text widget gets the focus and closes when it loses it. `tests/ios-sim.sh` taps an entry and types through `ZTK_TEST_TEXT`. |
| The marked text of an input method, such as Japanese (`UITextInput`), and `textContext` for corrections | done. `tests/ios-ime.sh` checks the marked text, an autocorrect replace, and the place of the candidates. |
| `wm attributes -orientation` and `-zoom`, `tk touchscreen`, and `tk appdata` | done. `tests/ios-sim.sh` taps a canvas in landscape at a zoom of 2 and checks the point of the finger, the press, and the release. |
| The files of an app in a writable folder: `ztk bundle` lists them in `ztk.files`, and the program copies them to `Library/Application Support/app`, the folder of `tk appdata`, at each start | done |
| The text system of the platform | done: `coretext.zig` uses `UIFont` on iOS, so SF Pro and SF Mono draw the text. |
| The files of a script, in the root folder `app/` (ztcl#938) | done |
| `ztk bundle --target aarch64-ios-simulator` | done |
| An icon of an iOS app | next |
| `ztk bundle --target aarch64-ios`, signed with the certificate of a developer, and the .ipa | next |
| `ztk app.tcl` starts the app in the simulator | next |
| A device | not tested |

![The test app in the iOS Simulator, light](images/ios-sim-light.png) ![The test app in the iOS Simulator, dark](images/ios-sim-dark.png)

## The state of the user page

The user page is [On iOS](../ios.md). All the runs behind it were in the iOS Simulator (iPhone 18 Pro, iOS 27, Xcode 27 on a Mac with Apple silicon), and none on an iPhone. A build for a device is signed, and `codesign -v --strict` accepts the apps of the three games, but no app of ztk has run on a device yet. The `devicectl` steps of the user page have not run with an app of ztk.

Each part of [The state](#the-state) that is done ran in the Simulator: the widgets drawn with Metal and the CPU fallback, touch, the soft keyboard, the life of the app, a turn, Dynamic Type, the dark mode, the safe area, `wm attributes -orientation` and `-zoom`, `tk touchscreen`, `tk appdata`, and the games of the Toys page with no change.

`ztk bundle -o Name.app --target aarch64-ios-simulator` on Linux or Windows, with a program built on a Mac (`--runner`), writes an unsigned app folder. That path is not tested.

The commands of the system of iOS (location, motion, sound, share, notifications, haptics) are planned as `ztcl::ios::` and `ztk::ios::`.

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

## Check list for an iPhone

These parts ran only in the Simulator. A person with an iPhone installs an app of each game of the Toys page and a script with an entry, and checks:

1. The app installs and starts from its icon, signed with the development certificate.
2. The renderer: a start with `xcrun devicectl device process launch --console --device DEVICE ID` prints the output of the app, with `ztk: renderer metal` and no `renderer cpu`. With `DEVICECTL_CHILD_ZTK_STATS=1` in the environment of that command, the `frames:` lines give the time of the draw. A game must stay under 16 ms.
3. Touch: a tap goes to the point of the finger, at the edges of the screen and beside the Dynamic Island, and two fingers hold two parts of a game.
4. The soft keyboard: it opens on a tap on an entry, it types letters, digits, and accented letters, Delete and Return work, and the entry stays above the keyboard when the script follows `tk insets`.
5. A turn of the phone by hand, with `wm attributes . -orientation any`: the app draws upright, with no stretch and no black band.
6. Home, the app switcher, the screen off and on, a call, and a return: the app draws again, with no black screen, and iOS does not end it.
7. The size of text and the dark mode of Settings, changed while the app runs.
8. The insets: no widget under the status bar, the Dynamic Island, or the bar of the home gesture, in portrait and in landscape.
9. An iPad: the app lists the iPhone and the iPad as its devices, so check the layout at the size of an iPad, in portrait and landscape.
