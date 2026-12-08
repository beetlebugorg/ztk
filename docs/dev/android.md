# Android

The Android backend (`src/platform/android.zig`, `src/android_main.zig`, ztk#305) runs a Tcl and Tk script as a `NativeActivity`. The APK has a `classes.dex` of listener classes that `src/bundle/dexztk.zig` writes, for the native views of Android (`tests/android-dex.sh`). The user pages are in [platforms/android](../platforms/android/README.md). This page has the state, the tests, the measurements, and the check list for a phone.

## The state

All the runs were in the Android emulator (x86-64), and none on a phone. The arm64 runtime builds, and each test ran in the x86-64 emulator, so Vulkan has run only on the software Vulkan of the emulator.

The runtime and the APK came out of the commands of the user page on Windows 11 and on Linux. macOS has the same commands, and no run on macOS was made. On Windows the test scripts of `tests/` run in Git Bash.

The composition of an input method (the keys of Chinese, Japanese, and Korean, a word from a swipe, and the corrections of the keyboard) needs a text editor of Android: a small Java class in the APK (issue #305).

The header of `src/platform/android.zig` says that `onDestroy` gives `terminate`. The `destroy` command of `doCmd` gives no lifecycle event: the activity goes, and the process and the script stay. So no `<<AppTerminate>>` comes on Android.

## Measurements

In the emulator (Android 16, x86-64, 1080x2400), Vulkan is lavapipe of the host (`llvmpipe` in the log), a Vulkan on the CPU. Tin Moon draws in about 29 ms with Vulkan and 31 ms with the CPU renderer, from the `frames:` lines of `adb shell setprop debug.ztk.stats 1`. These times show only that both paths work. A phone with a GPU is the measure.

## Tests

Each test gets the `ztk` program and the target as arguments, and runs on the running emulator, or on a phone with `-s SERIAL` where it has that flag:

| Test | What it checks |
|---|---|
| `tests/android-apk.sh` | The APK writer alone, with a native activity in C. |
| `tests/android-app.sh` | A button and an entry of `tests/android/app.tcl`, Home, and a return. |
| `tests/android-touch.sh` | The place of taps and drags on a canvas under the zoom and a turn, and a write and a read in `tk appdata`. |
| `tests/android-games.sh` | The games of the Toys page through `tests/android-device.sh`, with the renderer of each. |
| `tests/android-life.sh` | Home, Back, a turn, the soft keyboard, the font scale, the dark mode, a kill and a launch, and no ANR. It changes settings of the system, so it runs only on an emulator. |
| `tests/android-lists.sh` | The native lists: the `PopupMenu` of a `tk_optionMenu`, of a read-only `ttk::combobox`, and of the arrow of an editable one, with the current value checked, a tap on an item, and Back. |
| `tests/android-menus.sh` | The native menus: the `PopupMenu` of a `ttk::menubutton` with a check entry, a radio group, a cascade, and a disabled entry, a tap on each, Back, and a cascade of the drawn menu bar. |
| `tests/android-ime.sh` | The soft keyboard as a text editor (`src/platform/android/ime.zig`), on an emulator of 1080x2400 with Gboard: taps on the keys type a word with a typo, the space corrects it, a swipe types a word, and Backspace deletes. |
| `tests/android-dex.sh` | The classes of `classes.dex` in a native activity in C: they load, their native methods register, a `Button`, a `Switch`, and a `ListView` call back, and native code draws in a `SurfaceView` among the views. |
| `tests/android-native.sh` | The native views of `ztk::android` with `tests/android/native.tcl`, the script of `tests/ios/native.tcl` with the names of Android: 57 checks of the classes, the options, the events, the lists, the alerts, and the errors, and a picture of the action sheet. |

`tests/android-device.sh APK PACKAGE [actions]` installs an app, starts it, taps, makes screenshots, keeps the log of the app only, and removes the app. It changes no other app, data, or setting of the device.

```sh
zig build android -Dtarget=x86_64-linux-android -Doptimize=ReleaseFast
tests/android-life.sh zig-out/bin/ztk x86_64-linux-android
```

## Check list for a phone

These parts ran only in the emulator. A person with a phone runs `zig-out/bin/ztk --android` with a script for each, or `tests/android-games.sh -s SERIAL zig-out/bin/ztk aarch64-linux-android`, and checks:

1. The renderer line of the log: `renderer vulkan` with the name of the GPU, and no `renderer cpu`. With `adb shell setprop debug.ztk.stats 1`, the `frames:` lines give the time of the draw. A game must stay under 16 ms.
2. The turn of the screen: an app with `wm attributes . -orientation any`, turned to each side by hand, draws upright, with no stretch and no black band. The log has `turns 1` or `turns 3` in landscape.
3. Touch: a tap goes to the point of the finger, at the edges of the screen and under the notch, and two fingers hold two buttons of a game.
4. The soft keyboard of the phone (often Gboard or the keyboard of the maker): it opens on a tap on an entry, it types letters and digits, and Backspace and Enter work.
5. The back gesture of Android 14 and later (a swipe from the edge, with its animation): the app goes to the background, and the next launch shows it as it was.
6. Home, the screen off and on, a call, and a return: the app draws again, with no black screen and no "isn't responding" dialog.
7. The font size and the dark theme of the settings, changed while the app runs.
8. The insets: no widget under the status bar, the bar of the home gesture, or a cutout, in portrait and in landscape.
9. A tablet: the layout at its size, in portrait and landscape.
