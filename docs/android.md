# On Android

ztk runs a Tcl and Tk app on Android 10 and later, on arm64 and x86-64. `ztk bundle` writes the APK on any host, with no Android Studio, Gradle, or Java. The app is the script and the ztk runtime: a native activity with no Java code of its own.

## Build the runtime

The runtime is the library `libztk.so` for each target. Its build needs the Android NDK (r28c or later) in `ANDROID_NDK_HOME`:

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

## What works

- Each widget of Tk and ttk, drawn by the CPU renderer of ztk into the window of the activity, at the density of the screen.
- Touch: the first finger is the pointer, so a tap is a click and a drag is a drag ([On phones](mobile.md)).
- A hardware keyboard, such as the keyboard of the emulator.
- The life of the app: `<<AppBackground>>` and `<<AppForeground>>` at Home and at the return, with a full draw after the return.
- `tk insets` and `<<Insets>>` with the status bar, the bar of the home gesture, and the cutout of the screen, from the `WindowInsets` of Android.
- Each finger as its own events, `wm attributes -orientation` and `-zoom` (through `Activity.setRequestedOrientation` of Java and the density of the window), `tk touchscreen`, and `tk appdata` (the root folder of the app).
- The games of the [Toys](toys.md) page with no change: `ztk bundle -o Lamplighter.apk --target aarch64-linux-android docs/toys/lamplighter.tcl` gives the game in landscape, filling the screen, with a d-pad, A, B, and Start ([On phones](mobile.md#an-example-the-games-of-the-toys-page)).

## Not yet

- The soft keyboard: the native activity of Android has no text editor, so the keyboard of the screen does not open. A small text input class in the APK comes next (issue #305).
- The GPU: the runtime draws with the CPU renderer. Vulkan comes later.
- A run on an arm64 device: the arm64 runtime builds, and the tests ran in the x86-64 emulator.

## Test in the emulator

`tests/android-app.sh` bundles `tests/android/app.tcl`, installs it on the running emulator or device, taps its button and its entry, sends Home and a return, and checks the log:

```sh
zig build android -Dtarget=x86_64-linux-android
tests/android-app.sh zig-out/bin/ztk x86_64-linux-android
```

`tests/android-apk.sh` checks the APK writer alone with a native activity in C.
