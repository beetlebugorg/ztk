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

## How it starts

The start code of Zig 0.17 makes a `std.Io.Threaded` for `main(init)`, and `Threaded` does not compile for iOS. On iOS, the parameter of `main` is `std.process.Init.Minimal`, and `uikit.run` starts `UIApplicationMain`. When the first scene connects, the scene delegate runs the body of the program from the run loop, with the `Io` of `ztcl.procio` (libc). The body ends the process with its exit code.

## The state

| Part | State |
|---|---|
| A window that fills the scene, drawn with Metal | done |
| The frame clock (`CADisplayLink`) | done |
| Each finger as a `touch` event, and the first finger as button 1 in the core | done. `tests/ios-sim.sh` taps a button three times through `ZTK_TEST_TAPS`, because `simctl` has no command for a touch. |
| The scene states as `lifecycle` events | done |
| The safe area as `insets` events (`tk insets`) | done |
| The font scale of Dynamic Type | done |
| The light or dark appearance at the start | done |
| No draws in the background | done |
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
