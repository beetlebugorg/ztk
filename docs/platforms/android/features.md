# Android features

This page shows the parts of Android that a ztk app reaches: the native views of Android, the renderer, the life of the app, the files of the app, and the manifest.

## Native views of Android

The classes of `ztk::android` make the real views of the Android framework from a script: a navigation stack with a toolbar and a back arrow, tabs, lists, alerts, screens, labels, buttons, switches, text fields, and stacks, in the theme of the device. They follow the dark mode and the font size of the system, the keyboard of the phone types into a text field with each of its features, and TalkBack reads them. At a change of the dark mode while they show, they take the colors of the new mode, except the colors that a view of the framework takes from the theme when it is made, such as the track of a switch and the line under a text field: these change at the next start of the app. They have the classes and the options of `ztk::ios`, so the UI files of the two platforms differ in the namespace. The namespace exists only in an app on Android, so test it first:

```tcl
if {[namespace exists ztk::android]} {
    puts "the views of Android"
}
```

[`ztk::android`](../../commands/android/README.md) has each class, with pictures.

### A list with search

A [list screen](../../commands/android/listscreen.md) with `-search 1` has a search field over its rows. The script filters its rows in the method `search`. The script of iOS with `-editing 1` runs with no change, and a list of Android has no drag of its rows:

| Light | Dark |
|---|---|
| ![A list screen Names with the search field and the text al, the row Alan under it, and the soft keyboard](../../site/shots/android-native-names-light.png) | ![The same list in the dark mode of Android](../../site/shots/android-native-names-dark.png) |

```tcl
oo::class create Names {
    superclass ztk::android::ListScreen
    variable all shown
    constructor {} {
        set all {Ada Alan Grace Linus}
        set shown $all
        next -title Names -search 1
    }
    method rows {section} { llength $shown }
    method cell {section row cell} { $cell configure -text [lindex $shown $row] }
    method search {text} {
        set shown [lsearch -all -inline -nocase -glob $all *$text*]
        my reload
    }
}
ztk::android::app root [ztk::android::NavigationStack new [Names new]]
```

The pictures show [`examples/android-names.tcl`](../../../examples/android-names.tcl).

## The renderer

At the first frame the app opens the Vulkan of the system and draws each frame with it. When Vulkan does not open, or a draw fails, the CPU renderer of ztk draws the frame. The log gives the renderer, and the cause of the CPU path:

```
I ztk     : renderer vulkan: llvmpipe (LLVM 21.1.8, 256 bits)
I ztk     : renderer cpu: Vulkan: NoSwapchain: the window has no R8G8B8A8_UNORM swapchain
```

A system property selects the renderer at the next start of the app, with no new APK:

| Command | Description |
|---|---|
| `adb shell setprop debug.ztk.renderer cpu` | The CPU renderer. The values are `cpu`, `vulkan`, and `auto` (the default). |
| `adb shell setprop debug.ztk.stats 1` | The time of the draw in the log, for each 120 frames. |
| `adb shell am force-stop org.example.hello` | Stops the app, so the next start reads the properties. |

With `vulkan`, a failure of Vulkan still gives the CPU renderer, and the log has the cause as an error.

## The life of the app

Android can stop an app that is not in front. ztk sends `<<AppBackground>>`, `<<AppForeground>>`, and `<<LowMemory>>` to `.`. Android sends no `<<AppTerminate>>`. Save the state of the app at `<<AppBackground>>`:

```tcl
bind . <<AppBackground>> save_state
proc save_state {} {puts "save the state"}
```

[The life of the app](../phones.md#the-life-of-the-app) has each event and a full example.

## Files

At each start, the app copies the scripts and files of the APK to a folder in the internal storage of the app. That folder is:

- the folder of `tk appdata`,
- the root folder of the file commands.

Other apps cannot read it, and the file commands reach no folder out of it. Save data in a file with a name of its own, because the next start copies the files of the app again.

## The manifest and permissions

`ztk bundle` writes a manifest:

| Entry | Value |
|---|---|
| The package name, the label, the version | From `--id`, `-o` or `--name`, `--version`, and `--version-code`. |
| The minimum SDK | 29 (Android 10). |
| The target SDK | 36 (Android 16). On a tablet or an open foldable (a smallest width of 600 dp or more), Android 16 ignores the orientation of `wm attributes -orientation`, so a script lays out its window for each shape. Back goes to the system with no key event, and the app goes to the background. |
| The links and the files | With `--url-scheme` and `--file-type`: an intent filter of `VIEW` for each, the activity `org.ztk.Main`, and the launch mode `singleTask`, so a link goes to the app that runs ([Open a link or a file](../phones.md#open-a-link-or-a-file-in-the-app)). |
| The activity | Keeps its window at a turn of the screen and at a change of the size, the keyboard, the density, the dark mode, and the font scale, so the script gets each change as an event. |

The manifest asks only for the permissions of the capabilities of `--allow`: `android.permission.INTERNET` for `socket`, `android.permission.VIBRATE` and `android.permission.ACCESS_NETWORK_STATE` for `device`, and `android.permission.ACCESS_FINE_LOCATION` and `android.permission.ACCESS_COARSE_LOCATION` for `location`. Android grants the first three at the install, with no prompt; the user answers the two of the location in a dialog of the system. With no permission, the app has no network, location, camera, or microphone. `ztk bundle` has no option to add an entry to the manifest.

With `--allow device`, `ztcl::device` gives the battery, the network state, vibration, and haptics (see the page of `ztcl::device` in the docs of ztcl). The battery comes from `BatteryManager`, the network from `ConnectivityManager`, and the vibration from `Vibrator`. A watch reads the battery or the network every 2 seconds and runs its script when the value changes. The haptics are the predefined effects of Android: `light` is a tick, `medium` and `success` a click, `heavy` and `error` a heavy click, and `warning` a double click.

With `--allow sensors`, `ztcl::motion` reads the sensors of the NDK, which need no permission: the accelerometer, the gyroscope, and the rotation vector, in the units of ztcl. The heading is the azimuth of the rotation vector from magnetic north, as `SensorManager.getOrientation` gives it, and its key `true` is absent, since it needs a location. Android 12 and later give an app at most 200 readings a second without the permission `HIGH_SAMPLING_RATE_SENSORS`, which `ztk bundle` does not ask for.

With `--allow location`, `ztcl::location` reads the `LocationManager`. `request`, and a `get` or a `watch` before the first answer, show the dialog of the system through `org.ztk.Permit`, a translucent activity of the APK. Android does not say whether the user answered before, so the app keeps that in its preferences: `status` gives `undetermined` until the first request, and `denied` after a no. `-accuracy best` reads the GPS first, `balanced` the fused provider, and `low` the network, and each falls back to another provider that is on.

With `--allow audio`, `ztcl::audio` plays sounds with a `MediaPlayer`, which decodes WAV, MP3, AAC, Ogg, and the other formats of Android. It needs no permission. The session `solo` holds the audio focus, so other apps stop or lower their audio; `ambient` and `playback` give it back, since an app on Android has no silent switch to follow.

The audio engine of ztcl plays on the output of AAudio: `ztcl::audio configure -device default`, with a stream of low latency shared with the other apps. `tests/android-audio.sh` plays a quiet sine in an app on the emulator and checks the position of the engine.

Android freezes an app in the background, so its sound stops there. For sound that goes on in the background, give `--background audio` to `ztk bundle`, or `targets {android {background audio}}` in `ztcl.project`. It needs `--allow audio`. The manifest then has the foreground service `org.ztk.Playback` of the type `mediaPlayback`, and the permissions `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, and `POST_NOTIFICATIONS`. While the engine has its device open, the service runs and shows a notification with the name of the app. From Android 13 the notification shows only after the user grants `POST_NOTIFICATIONS`; with no grant the sound still plays. `tests/android-background.sh` sends the app to the background and checks the service and the sound.

The guides of the commands, with examples: [`ztcl::device`](https://beetlebug.org/ztcl/modules/device/), [`ztcl::location`](https://beetlebug.org/ztcl/modules/location/), [`ztcl::motion`](https://beetlebug.org/ztcl/modules/motion/), and [`ztcl::audio`](https://beetlebug.org/ztcl/modules/audio/). A WebAssembly module of `ztk::wasm::run` gets the same APIs as imports: the package `ztcl:device`, with the families `info`, `location`, `motion`, and `audio` ([the device APIs for WebAssembly](https://beetlebug.org/ztcl/modules/wasm-device/)). The app gives the module each family that it imports and that the app has the capability of, and the readings come to the export `app_event` with the events of the widgets.

## The games of the Toys page

The three games of the [Games](../../toys.md) page run on a phone through a host script ([An example: the games](../phones.md#an-example-the-games-of-the-toys-page)):

```sh
ztk bundle -o Lamplighter.apk --target aarch64-linux-android \
    docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl \
    docs/toys/native/toyhost.tcl
```

<!-- figure: android-toy-lamplighter | Lamplighter on an Android phone in landscape | Lamplighter on Android. -->

<!-- figure: android-toy-skatepond | Skate Pond on an Android phone in portrait | Skate Pond on Android. -->

<!-- figure: android-toy-tinmoon | Tin Moon on an Android phone in landscape | Tin Moon on Android. -->

The next page, [Limits](limits.md), lists what does not work on Android.
