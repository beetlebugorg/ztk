# On Android

ztk runs a Tcl and Tk script as an app on an Android phone or tablet, with Android 10 or later, on arm64 and x86-64. The app fills the screen, Vulkan draws it, and each widget works by touch. `ztk --android` runs a script on a phone or the emulator, and `ztk bundle` writes the APK on Windows, macOS, or Linux.

The parts that are the same on each phone are on [On phones](mobile.md): touch, the soft keyboard, the insets, the size of text, the dark mode, the life of the app, and `tk appdata`.

The pictures on this page show [`examples/platform-gallery.tcl`](../examples/platform-gallery.tcl), a script with the common widgets of ztk, in the Android emulator on a phone of 412 by 915 dp with Android 16. Copy it as a start for an app. These commands run it:

```sh
zig-out/bin/ztk --android examples/platform-gallery.tcl
adb shell cmd uimode night yes
```

| Light | Dark |
|---|---|
| ![The widget gallery on an Android phone in portrait, light: buttons, an entry, check and radio buttons, a listbox, a notebook, a combobox, a menubutton, a scale over a progressbar, and a text widget](site/shots/android-gallery-light.png) | ![The same gallery in the dark mode of Android](site/shots/android-gallery-dark.png) |

The widgets stay below the status bar and above the bar of the gesture through `tk insets`. The second command turns on the dark mode of Android, and the theme follows it while the app runs.

The notebook of the gallery has a tab with a treeview and a tab with a canvas. An app gets no arguments, so a file `gallery.state` next to the script opens the gallery in a state. The words of the file are in the comment at the top of the script:

```sh
printf 'tab=tree\n' > examples/gallery.state
zig-out/bin/ztk --android examples/platform-gallery.tcl examples/gallery.state
```

| The tab Tree | The tab Canvas |
|---|---|
| ![The gallery with the tab Tree open: a treeview of folders and files with their sizes, light](site/shots/android-gallery-tree-light.png) | ![The gallery with the tab Canvas open: a bar chart of five colored bars on a canvas, light](site/shots/android-gallery-canvas-light.png) |
| ![The tab Tree in the dark mode](site/shots/android-gallery-tree-dark.png) | ![The tab Canvas in the dark mode](site/shots/android-gallery-canvas-dark.png) |

## What you need

| To | You need |
|---|---|
| Build ztk and its Android runtime | Zig 0.17.0, and the Android NDK in `ANDROID_NDK_HOME`. The commands on this page use NDK r28c. |
| Write an APK | The `ztk` program, and the runtime of the target next to it |
| Install and run the app | `adb` of the Android platform-tools, and a phone with USB debugging on, or the emulator |

The build and `ztk bundle` need no Android Studio, Gradle, Java, or Android SDK. The app is a native activity. The APK has a small file of Java classes for the views of Android, which ztk writes with no Java tools. The build uses the NDK folder of the host: `windows-x86_64`, `darwin-x86_64`, or `linux-x86_64`.

## Build the runtime

The runtime is the library `libztk.so` of each target, in `zig-out/lib/ztk/runtime/TARGET/`:

```sh
export ANDROID_NDK_HOME=$HOME/android/android-ndk-r28c
# The ztk program of this computer:
zig build
# A phone or a tablet:
zig build android -Dtarget=aarch64-linux-android -Doptimize=ReleaseFast
# The emulator on an x86-64 computer:
zig build android -Dtarget=x86_64-linux-android -Doptimize=ReleaseFast
```

## Run a script on a phone or the emulator

`ztk --android` bundles the script for the device, installs the app, starts it, and prints the log of the app in the terminal until the app ends:

```sh
zig-out/bin/ztk --android main.tcl images/
```

```
ztk: org.ztk.main runs on Android 16 (x86_64); its log follows. Ctrl-C stops the log, and the app goes on.
renderer vulkan: llvmpipe (LLVM 21.1.8, 256 bits)
ztk: org.ztk.main ended
```

- `--device SERIAL` selects the device. With no `--device`, `ztk` uses `ANDROID_SERIAL`, else the one device of `adb devices`. With no device, or with a phone that shows the prompt of USB debugging, the command prints the cause and ends with the status 1.
- `ztk` finds adb in `ADB`, else in `platform-tools/adb` of `ANDROID_HOME` or `ANDROID_SDK_ROOT`, else in the PATH.
- The target comes from the ABI of the device (`arm64-v8a` or `x86_64`), and its runtime must be next to the program.
- The words after the script are files and folders of the app, as for `ztk bundle`. `--allow` adds capabilities to `file`, `channels`, and `clock`, and `--tcl` selects the Tcl release.
- The app stays on the device. `adb uninstall org.ztk.main` removes it.

## Make the APK

```sh
zig-out/bin/ztk bundle -o Hello.apk --target aarch64-linux-android \
    --id org.example.hello main.tcl images/
```

| Option | What it does |
|---|---|
| `-o Name.apk` | Writes an APK. |
| `--target T` | `aarch64-linux-android` for a phone or a tablet, and `x86_64-linux-android` for the emulator on an x86-64 computer. An APK has the runtime of one target. |
| `--id ID` | The package name. The default is `org.ztk.` and the letters of the name. |
| `--name NAME` | The label under the icon. The default is the name of `-o`. |
| `--version V` | The version name. The default is 1.0. |
| `--version-code N` | The version code. The default is 1. |
| `--allow CAPS` | The capabilities of the app. The default is `file,channels,clock`. |
| `--tcl 8.6\|9.1` | The Tcl and Tk release of the app. The default is 9.1. |
| `--sign-cert FILE` | Signs the APK with your certificate: a PEM file with the certificate of the signer first, then the rest of its chain. |
| `--sign-key FILE` | The private key of that certificate: a PEM file with no password, with a P-256, P-384, or RSA key. |

With no `--sign-cert`, `ztk bundle` signs the APK with the debug key of this computer. It makes the key at the first use, in `%APPDATA%\ztk\android-debug.pem` on Windows, and in `ztk/android-debug.pem` of `XDG_CONFIG_HOME` or `~/.config` on the other systems. An APK with the debug key is debuggable. Sign an APK that you give to other people with your own key.

## Install the APK

```sh
adb install Hello.apk
```

A person can also install the APK from a file, after they allow apps from that source in the settings of the phone.

## See the output of the script

`puts` and the errors of the script go to the log of the system with the tag `ztk`. `ztk --android` shows the log of the app in the terminal. For an app that you installed with `adb install`, show the log with this command:

```sh
adb logcat -s ztk
```

## The parts of Android

### The renderer

At the first frame the app opens the Vulkan of the system and draws each frame with it. When Vulkan does not open, or a draw fails, the CPU renderer of ztk draws the frame. The log gives the renderer, and the cause of the CPU path:

```
I ztk     : renderer vulkan: llvmpipe (LLVM 21.1.8, 256 bits)
I ztk     : renderer cpu: Vulkan: NoSwapchain: the window has no R8G8B8A8_UNORM swapchain
```

A system property selects the renderer at the next start of the app, with no new APK:

```sh
# cpu, vulkan, or auto (the default):
adb shell setprop debug.ztk.renderer cpu
# The time of the draw in the log, each 120 frames:
adb shell setprop debug.ztk.stats 1
adb shell am force-stop org.example.hello
```

With `vulkan`, a failure of Vulkan still gives the CPU renderer, and the log has the cause as an error.

### Back

The Back key and the back gesture go to the system. They send the app to the background as Home does, and the script continues. The next launch shows the app as it was. `exit` ends the app.

### The soft keyboard

The keyboard sends key events. These keys type into the widget: the Latin letters, the digits, the space, the comma, the period, Backspace (the key `BackSpace`), and Enter (the key `Return`). A hardware keyboard, such as the keyboard of the emulator, gives the same keys, the Tab, Escape, Delete, Home, and End keys, and the arrows.

| The keyboard | A menu |
|---|---|
| ![The gallery after a tap on its entry: the entry has the focus, and the keyboard of Android covers the lower part of the screen](site/shots/android-gallery-keyboard.png) | ![The gallery after a tap on its menubutton: the menu of fruit opens below the button](site/shots/android-gallery-menu.png) |

On the left, a tap on the entry of the gallery opened the keyboard. The gallery moves its bottom edge above the keyboard with the `keyboard` value of `tk insets`, so the entry stays in view. On the right, a tap on the menubutton opened its menu. The words `focus=entry` and `menu=1` in `gallery.state` open these states.

### The screen

The app runs on a phone and on a tablet, in the four orientations, and fills the screen. `tk insets` has the status bar, the bar of the gesture, and the cutout of the camera, from the `WindowInsets` of Android. The app draws under the status bar and the bar of the gesture, and their icons follow the background of `.`: dark icons over a light background, and light icons over a dark one.

When the window is wider than it is tall, the gallery puts its two groups of widgets side by side. These pictures show the gallery with one more line at the end of the script, `wm attributes . -orientation landscape`:

![The gallery on an Android phone in landscape, light: the buttons, the entry, the check and radio buttons, and the listbox on the left, the notebook, the combobox, the menubutton, the scale, the progressbar, and the text widget on the right](site/shots/android-gallery-landscape-light.png)

![The same gallery in landscape, dark](site/shots/android-gallery-landscape-dark.png)

On a tablet of 800 by 1280 dp the gallery uses two columns in portrait too. The emulator of a phone takes the size and the density of a tablet with `adb shell wm size 1600x2560` and `adb shell wm density 320`, and `wm size reset` and `wm density reset` give the phone back:

| Light | Dark |
|---|---|
| ![The gallery on an Android tablet in portrait, light, in two columns](site/shots/android-gallery-tablet-light.png) | ![The gallery on an Android tablet in portrait, dark](site/shots/android-gallery-tablet-dark.png) |

### Files

The app copies the scripts and files of the APK to a folder in the internal storage of the app at each start. That folder is the folder of `tk appdata` and the root folder of the file commands. Other apps cannot read it, and the file commands reach no folder out of it.

### The manifest and permissions

`ztk bundle` writes a manifest with the package name, the label, the version, the minimum SDK 29 (Android 10), and the target SDK 35. The activity keeps its window at a turn of the screen and at a change of the size, the keyboard, the density, the dark mode, and the font scale, so the script gets each change as an event.

The app asks for one permission only: with `--allow socket`, the manifest has `android.permission.INTERNET`. With no permission, the app has no network, location, camera, or microphone. `ztk bundle` has no option to add an entry to the manifest.

## Limits

- `--icon` has no Android form. The APK has the default icon of Android.
- `ztk bundle` writes an APK. Google Play accepts only an Android App Bundle (AAB) for a new app, and `ztk bundle` does not write one.
- The soft keyboard types only the keys of [The soft keyboard](#the-soft-keyboard). Accented letters, the other signs, and the letters of other scripts do not type.
- The composition of an input method (Chinese, Japanese, Korean), a word from a swipe, and the corrections of the keyboard do not work.
- Android sends no `<<AppTerminate>>`.
- Native APIs of Android, such as the location and the sensors, are not available yet.
- The limits of touch on each phone are in [On phones](mobile.md#limits).
