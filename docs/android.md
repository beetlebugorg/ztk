# On Android

ztk runs a Tcl and Tk script as an Android app, on Android 10 and later, on arm64 and x86-64. `ztk bundle` writes the APK on Windows, macOS, or Linux, with no Android Studio, Gradle, Java, or SDK. The app is the script and the ztk runtime: a native activity with no Java code of its own.

This page goes from a script to an app on a phone. The parts that a script sees on each phone (touch, the life of the app, the insets, the soft keyboard) are on [On phones](mobile.md).

All the runs behind this page were in the Android emulator (x86-64), and none on a phone: [What a phone must check](#what-a-phone-must-check) lists what a person with a phone must try.

## What you need

| To | You need |
|---|---|
| Build ztk and its Android runtime | Zig 0.17.0, and the Android NDK r28c or later in `ANDROID_NDK_HOME` |
| Write an APK | The `ztk` program and the runtime of the target next to it |
| Install and run the app | `adb` of the Android platform-tools, and a phone with USB debugging on, or the emulator |

The NDK gives bionic (the C library of Android), `libandroid.so` and `liblog.so`, and `glslc`, which compiles the shaders of Vulkan. The build uses the NDK folder of the host: `windows-x86_64`, `darwin-x86_64`, or `linux-x86_64`. On Windows the test scripts of `tests/` run in Git Bash.

The runtime and the APK came out of these commands on Windows 11 and on Linux. macOS has the same commands, and no run on macOS is behind this page.

## 1. Write the script

A script for a phone is a Tk script. It can ask whether the screen is a touch screen, and keep its widgets out of the bars of the system:

```tcl
label .l -text "Hello"
button .b -text "Tap me" -command {.l configure -text "Tapped"}
entry .e
pack .l .b .e -padx 20 -pady 10
bind . <<Insets>> {
    set i [tk insets .]
    . configure -padx [dict get $i left] -pady [dict get $i top]
}
if {[tk touchscreen]} {puts "a touch screen"}
```

The same script runs on a desktop with `ztk main.tcl`: the fast way to try it.

## 2. Build the runtime

The runtime is the library `libztk.so` for each target, in `zig-out/lib/ztk/runtime/TARGET/`:

```sh
export ANDROID_NDK_HOME=$HOME/android/android-ndk-r28c
zig build                                                                  # the ztk program of this computer
zig build android -Dtarget=aarch64-linux-android -Doptimize=ReleaseFast    # a phone
zig build android -Dtarget=x86_64-linux-android -Doptimize=ReleaseFast     # the emulator on an x86-64 computer
```

A release build has no debug info, so the runtime has the same bytes on each host.

## 3. Run it on a phone or the emulator

`ztk --android` bundles the script for the device, installs the app, starts it, and prints the log of the app in the terminal until the app ends:

```sh
zig-out/bin/ztk --android main.tcl images/
```

```
ztk: org.ztk.main runs on Android 16 (x86_64); its log follows. Ctrl-C stops the log, and the app goes on.
renderer vulkan: llvmpipe (LLVM 21.1.8, 256 bits)
a touch screen
ztk: org.ztk.main ended
```

- The device: the one device of `adb devices`, or `--device SERIAL`, or `ANDROID_SERIAL`. With no device, or a phone that waits for the prompt of USB debugging, the command says so and ends with the status 1.
- adb: `ADB`, else `platform-tools/adb` of `ANDROID_HOME` or `ANDROID_SDK_ROOT`, else `adb` of the PATH.
- The target comes from the ABI of the device (`arm64-v8a` or `x86_64`), and its runtime must be next to the program.
- The words after the script are files of the app, as for `ztk bundle`. `--allow` adds capabilities to file, channels, and clock, and `--tcl` gives the Tcl release.
- The log has `puts`, the errors of ztk, and a fatal signal of the app. The app stays on the device: `adb uninstall org.ztk.main` removes it.

## 4. Make the APK

```sh
zig-out/bin/ztk bundle -o Hello.apk --target aarch64-linux-android --id org.example.hello main.tcl images/
```

- `--target`: `aarch64-linux-android` for a phone, `x86_64-linux-android` for the emulator on an x86-64 computer. An APK has the runtime of one target.
- `--id`: the package name of the app; the default is `org.ztk.` and the letters of the name. `--name` gives the label under the icon. The APK has the default icon of Android.
- The scripts and files go in the APK, and the runtime copies them to the folder of the app at the start. The main script runs as with the `ztk` program.
- `--allow` sets the capabilities of the app; the default is `file,channels,clock`, and the file commands stay inside the folder of the app (`tk appdata`). The APK asks for no permission of Android, so the app has no network, location, camera, or microphone.
- The APK is signed with the debug key of this computer, made at the first use (`%APPDATA%\ztk\android-debug.pem` on Windows, `~/.config/ztk/android-debug.pem` else). `--sign-cert` and `--sign-key` sign with your key ([Command line](cli.md)).

## 5. Install it

```sh
adb install Hello.apk
```

A person can also install the APK from a file, after they allow apps from that source in the settings of the phone. Google Play accepts only an Android App Bundle (AAB) for a new app, which `ztk bundle` does not write yet.

## What works

- Each widget of Tk and ttk, drawn with Vulkan or by the CPU renderer of ztk into the window of the activity, at the density of the screen ([The renderer](#the-renderer)).
- Touch: the first finger is the pointer, so a tap is a click and a drag is a drag, and each finger has its own events ([On phones](mobile.md)).
- A hardware keyboard, such as the keyboard of the emulator.
- The soft keyboard: a focus in an entry or a text widget opens it, and its keys type into the widget as key events. The keyboard shows for the view of the window, and that view is no text editor of Android, so the input method sends keys: Latin letters, digits, Backspace, and Enter work, and a composition does not ([Not yet](#not-yet)).
- The life of the app: `<<AppBackground>>` and `<<AppForeground>>` at Home and at the return, with a full draw after the return. Back leaves the app as Home does: the activity goes, and the process and the script stay, so the next launch shows the app as it was. After a kill of the process (by the system, or `adb shell am kill`), the next launch runs the script from the start: a script keeps its state in `tk appdata`. `exit` ends the app.
- A turn of the screen, a new font scale, and the dark mode come to the running app with no new activity: the window gets the new size, the named fonts follow the font scale of the system, and the colors follow the dark mode.
- `tk insets` and `<<Insets>>` with the status bar, the bar of the home gesture, and the cutout of the screen, from the `WindowInsets` of Android.
- `wm attributes -orientation` and `-zoom`, `tk touchscreen`, and `tk appdata` (the root folder of the app).
- The games of the [Toys](toys.md) page with no change ([On phones](mobile.md#an-example-the-games-of-the-toys-page)).

## Not yet

- A run on a phone. The arm64 runtime builds, and each test ran in the x86-64 emulator, so Vulkan has run only on the software Vulkan of the emulator.
- The composition of an input method: the keys of Chinese, Japanese, and Korean, a word from a swipe, and the corrections of the keyboard need a text editor of Android, a small Java class in the APK (issue #305).
- An icon from `--icon`, permissions of Android, and an Android App Bundle for Google Play.
- The commands of the system of Android (location, sensors, sound, share, notifications), which come as `ztcl::android::` and `ztk::android::`.

## What a phone must check

These parts ran only in the emulator. A person with a phone runs `zig-out/bin/ztk --android` with a script for each, or `tests/android-games.sh -s SERIAL zig-out/bin/ztk aarch64-linux-android`, and checks:

1. The renderer line of the log: `renderer vulkan` with the name of the GPU, and no `renderer cpu`. With `adb shell setprop debug.ztk.stats 1`, the `frames:` lines give the time of the draw; a game should stay under 16 ms.
2. The turn of the screen: an app with `wm attributes . -orientation any`, turned to each side by hand, draws upright, with no stretch and no black band. The log has `turns 1` or `turns 3` in landscape.
3. Touch: a tap lands where the finger is, at the edges of the screen and under the notch, and two fingers hold two buttons of a game.
4. The soft keyboard of the phone (often Gboard or the keyboard of the maker): it opens on a tap on an entry, it types letters and digits, and Backspace and Enter work. A swipe and a correction do not work yet.
5. The back gesture of Android 14 and later (a swipe from the edge, with its animation): the app goes to the background, and the next launch shows it as it was.
6. Home, the screen off and on, a call, and a return: the app draws again, with no black screen and no "isn't responding" dialog.
7. The font size and the dark theme of the settings, changed while the app runs.
8. The insets: no widget under the status bar, the bar of the home gesture, or a cutout, in portrait and in landscape.
9. A tablet: the layout at its size, in portrait and landscape.

## The renderer

At the first frame the runtime opens Vulkan: it loads `libvulkan.so` of the system at run time, makes a surface of the window (`VK_KHR_android_surface`) and a swapchain, and draws each frame into it with the shaders of the Vulkan renderer of Linux. It uses the CPU renderer when one of these steps fails: no `libvulkan.so`, no device, no `VK_KHR_swapchain`, no `R8G8B8A8_UNORM` format for the window, or a failed draw later. The log says which renderer draws, and why the CPU renderer draws:

```
I ztk     : renderer vulkan: llvmpipe (LLVM 21.1.8, 256 bits)
I ztk     : renderer cpu: Vulkan: NoSwapchain: the window has no R8G8B8A8_UNORM swapchain
```

The swapchain follows the turn of the display (its `currentTransform`), so the compositor does not turn each frame again: the shaders draw the scene turned, and the swapchain is made again when the size or the turn changes, also for a turn of 180 degrees with no new size. The swapchain and the surface go away when the window goes away (Home, the screen off) and come back with the next window.

A system property forces a renderer at the next start of the app; it needs no new APK:

```sh
adb shell setprop debug.ztk.renderer cpu      # or vulkan, or auto (the default)
adb shell setprop debug.ztk.stats 1           # the time of the draw in the log, each 120 frames
adb shell am force-stop org.example.hello
```

With `vulkan`, a failure still gives the CPU renderer, and the log has the cause as an error. With `debug.ztk.stats`, the log gets lines such as `frames: vulkan, 120 frames, draw 29.06 ms mean, 38.41 ms most, turns 1`: the time from the start of the draw to the end of the present, with the wait of the GPU.

In the emulator (Android 16, x86-64, 1080x2400), Vulkan is lavapipe of the host (`llvmpipe` in the log), a Vulkan on the CPU, and Tin Moon draws in about 29 ms with Vulkan and 31 ms with the CPU renderer. These times say only that both paths work: a phone with a GPU is the measure.

## Tests

Each test gets the `ztk` program and the target as arguments, and runs on the running emulator, or on a phone with `-s SERIAL` where it has that flag:

| Test | What it checks |
|---|---|
| `tests/android-apk.sh` | The APK writer alone, with a native activity in C. |
| `tests/android-app.sh` | A button and an entry of `tests/android/app.tcl`, Home, and a return. |
| `tests/android-touch.sh` | The place of taps and drags on a canvas under the zoom and a turn, and a write and a read in `tk appdata`. |
| `tests/android-games.sh` | The games of the Toys page through `tests/android-device.sh`, with the renderer of each. |
| `tests/android-life.sh` | Home, Back, a turn, the soft keyboard, the font scale, the dark mode, a kill and a launch, and no ANR. It changes settings of the system, so it runs only on an emulator. |

`tests/android-device.sh APK PACKAGE [actions]` installs an app, starts it, taps, makes screenshots, keeps the log of the app only, and removes the app; it changes no other app, data, or setting of the device.

```sh
zig build android -Dtarget=x86_64-linux-android -Doptimize=ReleaseFast
tests/android-life.sh zig-out/bin/ztk x86_64-linux-android
```
