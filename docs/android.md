# On Android

ztk runs a Tcl and Tk app on Android 10 and later, on arm64 and x86-64. `ztk bundle` writes the APK on any host, with no Android Studio, Gradle, or Java. The app is the script and the ztk runtime: a native activity with no Java code of its own.

## Build the runtime

The runtime is the library `libztk.so` for each target. Its build needs the Android NDK (r28c or later) in `ANDROID_NDK_HOME`, for bionic and for `glslc` of `shader-tools/`, which compiles the shaders of Vulkan:

```sh
export ANDROID_NDK_HOME=$HOME/android/android-ndk-r28c
zig build                                          # the ztk program of this computer
zig build android -Dtarget=aarch64-linux-android   # zig-out/lib/ztk/runtime/aarch64-linux-android/libztk.so
zig build android -Dtarget=x86_64-linux-android    # for the emulator on an x86-64 computer
```

## Make the app

```sh
zig-out/bin/ztk bundle -o Hello.apk --target aarch64-linux-android --id org.example.hello main.tcl images/
adb install Hello.apk
```

`ztk bundle` reads the runtime of the target from `lib/ztk/runtime/TARGET/` next to the program, or from `--runner FILE`. The scripts and files go in the APK, and the runtime copies them to the folder of the app at the start. The main script runs as with the `ztk` program, with the capabilities of `--allow`. `puts` goes to the log of the system: `adb logcat -s ztk`.

The app has the debug key of this computer, made at the first use. A release for Google Play needs your key: `--sign-cert` and `--sign-key` ([Command line](cli.md)).

## Run a script on a device

`ztk --android` does the steps of a test run in one command: it bundles the script for the device, installs the app, starts it, and prints the log of the app in the terminal until the app ends.

```sh
zig-out/bin/ztk --android main.tcl images/
```

```
ztk: org.ztk.main runs on Android 16 (x86_64); its log follows. Ctrl-C stops the log, and the app goes on.
renderer vulkan: llvmpipe (LLVM 21.1.8, 256 bits)
hello
ztk: org.ztk.main ended
```

- The device: the one device of `adb devices`, or `--device SERIAL`, or `ANDROID_SERIAL`. An emulator and a phone with USB debugging both work. With no device, or a device that waits for the prompt of USB debugging, the command says so and ends with the status 1.
- adb: `ADB`, else `platform-tools/adb` of `ANDROID_HOME` or `ANDROID_SDK_ROOT`, else `adb` of the PATH.
- The target comes from the ABI of the device (`arm64-v8a` or `x86_64`), and its runtime must be next to the program: `zig build android -Dtarget=...` first.
- The words after the script are files of the app, as for `ztk bundle`. `--allow` adds capabilities to file, channels, and clock, and `--tcl` gives the Tcl release.
- The log has `puts`, the errors of ztk, and a fatal signal of the app. The APK goes to the temporary folder, and the app stays on the device: `adb uninstall org.ztk.main` removes it.

## What works

- Each widget of Tk and ttk, drawn with Vulkan or by the CPU renderer of ztk into the window of the activity, at the density of the screen ([The renderer](#the-renderer)).
- Touch: the first finger is the pointer, so a tap is a click and a drag is a drag ([On phones](mobile.md)).
- A hardware keyboard, such as the keyboard of the emulator.
- The soft keyboard: a focus in an entry or a text widget opens it, and its keys type into the widget as key events. The keyboard shows for the view of the window, and that view is no text editor of Android, so the input method sends keys: Latin letters, digits, Backspace, and Enter work, and a composition does not ([Not yet](#not-yet)).
- The life of the app: `<<AppBackground>>` and `<<AppForeground>>` at Home and at the return, with a full draw after the return. Back leaves the app as Home does: the activity goes, and the process and the script stay, so the next launch shows the app as it was. After a kill of the process (by the system, or `adb shell am kill`), the next launch runs the script from the start: a script keeps its state in `tk appdata`.
- A turn of the screen, a new font scale, and the dark mode come to the running app with no new activity: the window gets the new size, the named fonts follow the font scale of the system, and the colors follow the dark mode.
- `tk insets` and `<<Insets>>` with the status bar, the bar of the home gesture, and the cutout of the screen, from the `WindowInsets` of Android.
- Each finger as its own events, `wm attributes -orientation` and `-zoom` (through `Activity.setRequestedOrientation` of Java and the density of the window), `tk touchscreen`, and `tk appdata` (the root folder of the app).
- The games of the [Toys](toys.md) page with no change: `ztk bundle -o Lamplighter.apk --target aarch64-linux-android docs/toys/lamplighter.tcl` gives the game in landscape, filling the screen, with a d-pad, A, B, and Start ([On phones](mobile.md#an-example-the-games-of-the-toys-page)).

## Not yet

- The composition of an input method: the keys of Chinese, Japanese, and Korean, a word from a swipe, and the corrections of the keyboard need a text editor of Android, a small Java class in the APK (issue #305).
- A run on an arm64 device: the arm64 runtime builds, and the tests ran in the x86-64 emulator. So Vulkan has run only on the software Vulkan of the emulator, and the times of [The renderer](#the-renderer) are not the times of a phone.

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

## Test in the emulator

`tests/android-app.sh` bundles `tests/android/app.tcl`, installs it on the running emulator or device, taps its button and its entry, sends Home and a return, and checks the log:

```sh
zig build android -Dtarget=x86_64-linux-android
tests/android-app.sh zig-out/bin/ztk x86_64-linux-android
```

`tests/android-apk.sh` checks the APK writer alone with a native activity in C. `tests/android-life.sh` checks Home, Back, a turn, the soft keyboard, the font scale, the dark mode, a kill and a launch, and that no ANR came; it changes settings of the system, so it runs only on an emulator. `tests/android-touch.sh` checks the place of taps and drags on a canvas under the zoom and a turn, and `tests/android-games.sh` plays the games of the Toys page through `tests/android-device.sh`, which also prints the renderer of the app.
