# iOS

The UIKit backend (`src/platform/uikit.zig`, ztk#306) runs the `ztk` program in the iOS Simulator. The goal is one command: `ztk bundle --target aarch64-ios` writes the .ipa of a Tcl and Tk app, and `ztk app.tcl` on a Mac can start the app in the simulator. This page has the state and the steps.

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

## How it starts

The start code of Zig 0.17 makes a `std.Io.Threaded` for `main(init)`, and `Threaded` does not compile for iOS. On iOS, the parameter of `main` is `std.process.Init.Minimal`, and `uikit.run` starts `UIApplicationMain`. When the first scene connects, the scene delegate runs the body of the program from the run loop, with the `Io` of `ztcl.procio` (libc). The body ends the process with its exit code.

## The state

| Part | State |
|---|---|
| A window that fills the scene, drawn with Metal | done |
| The frame clock (`CADisplayLink`) | done |
| Each finger as a `touch` event, and the first finger as button 1 in the core | done. `tests/ios-sim.sh` taps a button three times through `ZTK_TEST_TAPS`, because `simctl` has no command for a touch. |
| The scene states as `lifecycle` events | done. `tests/ios-robust.sh` brings the Settings app to the front and back, and checks `<<AppBackground>>` and `<<AppForeground>>`. |
| The safe area as `insets` events (`tk insets`), and the size after each turn | done. `tests/ios-robust.sh` turns the app to landscape and back to portrait, and checks the size and the insets after each turn. |
| The font scale of Dynamic Type, at the start and at each change | done. A `font-size` of a theme in px or pt grows with it. `tests/ios-robust.sh` sets the size of text of the simulator to `extra-extra-large` and checks that a label grows. |
| The light or dark appearance, at the start and at each change | done. `tests/ios-robust.sh` checks `ztk::style scheme` after `simctl ui appearance dark`. |
| No draws in the background | done |
| A memory warning as `<<LowMemory>>` | done. `tests/ios-robust.sh` writes the file of `SIMULATOR_MEMORY_WARNINGS`, which libdispatch of the simulator watches, and the app must still run at the end. |
| The soft keyboard and text input (`UITextInput`, `textContext`) | next |
| `wm attributes -orientation` and `-zoom`, `tk touchscreen`, and `tk appdata` | done. `tests/ios-sim.sh` taps a canvas in landscape at a zoom of 2 and checks the point of the finger, the press, and the release. |
| The files of an app in a writable folder: `ztk bundle` lists them in `ztk.files`, and the program copies them to `Library/Application Support/app`, the folder of `tk appdata`, at each start | done |
| The text system of the platform | not yet: `coretext.zig` uses `NSFont` of AppKit. The bundled fonts draw the text. |
| The files of a script, in the root folder `app/` (ztcl#938) | done |
| `ztk bundle --target aarch64-ios-simulator` | done |
| An icon of an iOS app | next |
| `ztk bundle --target aarch64-ios`, signed with the certificate of a developer, and the .ipa | next |
| `ztk app.tcl` starts the app in the simulator | next |
| A device | not tested |

![The test app in the iOS Simulator, light](images/ios-sim-light.png) ![The test app in the iOS Simulator, dark](images/ios-sim-dark.png)
