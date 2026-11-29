# iOS

The UIKit backend (`src/platform/uikit.zig`, ztk#306) runs the `ztk` program in the iOS Simulator. The goal is one command: `ztk bundle --target aarch64-ios` writes the .ipa of a Tcl and Tk app, and `ztk app.tcl` on a Mac can start the app in the simulator. This page has the state and the steps.

## Build and run

The build needs Xcode for the iOS SDK. When `xcode-select` points to the command line tools, set `DEVELOPER_DIR`:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
zig build -Dtarget=aarch64-ios-simulator
tests/ios-sim.sh zig-out/ios-sim.png
```

`tests/ios-sim.sh` builds the program, puts it in `zig-out/ios-sim/ZtkTest.app` with `tests/ios/main.tcl` as `main.tcl`, signs the app ad hoc, installs it in the first iPhone simulator, starts it, waits for the line `ztk-ios: ready` of the script, and saves a screenshot. The `test-ios` job of CI runs it.

With no script argument, the program on iOS runs `main.tcl` from the folder of the app.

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
| `wm attributes -orientation` and `tk touchscreen` for `ztk::toy` | next |
| The text system of the platform | not yet: `coretext.zig` uses `NSFont` of AppKit. The bundled fonts draw the text. |
| The files of a script | not yet: ztcl has no file layer for iOS, so the default grant of the program on iOS has no files |
| `ztk bundle --target aarch64-ios-simulator` and `aarch64-ios`, the .ipa | next |
| A device | not tested |

![The test app in the iOS Simulator, light](images/ios-sim-light.png) ![The test app in the iOS Simulator, dark](images/ios-sim-dark.png)
