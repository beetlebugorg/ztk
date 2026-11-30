# Android as a first-class platform: the plan

The goal: a developer builds, runs, tests, and ships an Android app with ztk and has each thing that a developer with Kotlin and Android Studio has, for the apps that ztk is for. The app looks native, works with TalkBack, reaches the services of the phone, and goes to Google Play from one project, with no Gradle project and no Java on the build host.

This page lists what ztk has on Android today, what is missing, and the work in order. It has the shape of [ios-first-class.md](ios-first-class.md), so the two platforms move together. The design of the native views is in [native-mobile-ui.md](native-mobile-ui.md), and this plan uses its work items by number. The state of the backend is in [android.md](android.md).

## What "first-class" means

Each statement below must be true, and a test or a shipped sample app proves it:

1. **Ship.** `ztk bundle` makes an Android App Bundle that Google Play accepts: an adaptive icon, the permissions with their runtime requests, the target SDK of the policy of Play, 16 KB pages, and the signature of an upload key.
2. **Look native.** A script builds each common screen of Android from the views of the framework: a toolbar, a navigation stack with the back gesture, lists, tabs, forms, dialogs, menus, search, and pickers, in the theme of the device, light and dark.
3. **Accessible.** TalkBack, Switch Access, the font size, and the other settings of accessibility work in each native view and each Tk widget.
4. **Type well.** Each keyboard and each input method types into each text widget: composition of Chinese, Japanese, and Korean, swipe typing, corrections, voice typing, the selection handles, and the menu of copy and paste.
5. **Reach the phone.** The services that apps use most have a command: files, photos, the camera, the share sheet, notifications, location, sensors, haptics, the keystore, and links.
6. **Fit each screen.** Tablets, foldables, and ChromeOS: windows of any size, split screen and free windows, the pointer, a hardware keyboard with shortcuts, and a layout in two panes on a large screen.
7. **Develop fast.** A new project from one command, a run in the emulator and on a device from one command, a reload with no reinstall, the debugger, logs, crash reports, and tests in the emulator.
8. **Stay current.** Each new Android gets a check of its API changes in the first weeks, and each August the target SDK of Play moves with the policy.

## Today

| Part | State |
|---|---|
| Tk on phones and tablets: Vulkan with the CPU renderer as a fallback, touch, multiple fingers, insets, rotation, dark mode, the font scale, the life of the app, `tk appdata`, Back | Works in the emulator (Android 16, x86-64). `tests/android-*.sh` run by hand |
| `ztk --android` on a device or the emulator; `ztk bundle` to `.apk` with the debug key or `--sign-cert` and `--sign-key` | Works in the emulator. No run on a phone yet: the arm64 runtime builds and has not run |
| Scroll with a finger, with a glide | Merged (ztk#487) |
| Long press as button 3, the pinch events, the tap of an option menu | ztk#488, in review |
| The icons of the system bars over the app | Merged (ztk#480): they follow the background of the window |
| The Java classes of the listeners (`classes.dex`), and the theme of the device | ztk#492, in review |
| Native views (`ztk::android`, design items 4 and 6) | Not started: the call path to the main thread comes after ztk#491 |
| App icon | `ztk bundle --icon`: the legacy icon of each density and an adaptive icon, with a resource table of ztk (`bundle/arsc.zig`). No monochrome layer for the themed icons of Android 13 yet |
| Android App Bundle (`.aab`) | Missing. Play accepts only a bundle for a new app |
| Permissions | `INTERNET` from `--allow socket`, `VIBRATE` and `ACCESS_NETWORK_STATE` from `--allow device`, and the fine and coarse location from `--allow location`, which `ztcl::location` asks for at run time (`org.ztk.Permit`) |
| Accessibility of Tk widgets | Missing: TalkBack reads no Tk widget |
| Input methods (composition), corrections, swipe typing | Missing: the keyboard sends key events of Latin letters, digits, Backspace, and Enter |
| Text of the system | Missing: Tk text uses the TrueType faces that ztk bundles, so the scripts with no face in them show no glyph |
| Services of the phone | Missing |
| Tablets, foldables, ChromeOS | Partly: the app fills any window and follows a change of size. Nothing else is tested |

## What Android 16 changes

ztk targets SDK 36 (Android 16) since item 2 below. The policy of Play moves the target SDK each year. With target 36:

- **Predictive back.** The system no longer calls `onBackPressed` and no longer sends `KEYCODE_BACK` to the app. ztk gives that key to the system already, so a Tk app goes to the background at Back as before. The window of the native views registers `org.ztk.Back` (ztk#492) as an `OnBackInvokedCallback`, so Back pops a navigation stack.
- **Edge to edge with no opt-out.** ztk draws under the system bars already, with the insets from `tk insets`, so this changes no layout.
- **Large screens.** On a screen with a smallest width of 600 dp or more, the system ignores the orientation, the resizability, and the aspect ratio of the manifest. So `wm attributes -orientation` is a hint on a tablet. A game is exempt with `android:appCategory="game"` in the manifest, and a later option of `ztk bundle` gives that attribute to the apps of the games of the Toys page.

From November 2025, Play asks an app that targets Android 15 or later for pages of 16 KB. ztk links its library with 16 KB pages and aligns it to 16 KiB in the APK. The emulator image `google_apis_ps16k` of this computer runs with 16 KB pages, and a test on it is part of item 1.

This computer has the system images of Android 16 and no SDK of a later Android. The check of each later release is item 31.

## What ztk cannot reach with the framework alone

Some services of Android exist only in libraries, outside the framework: Google Play Billing (purchases in the app, which the policy of Play asks for digital goods), Firebase Cloud Messaging (push notifications), and the views of Material 3 (bottom navigation, chips, a floating action button, the date picker of Material). Rule 7 of ztk adds no dependency, and a library comes as Java bytecode, which a build turns into dex with `d8` of the Android SDK and a Java runtime.

The views of the framework cover each common screen, with the look of the theme of the device (`Theme.DeviceDefault.DayNight`). The rest of the plan uses only the framework and the NDK. The libraries are phase 6, after a decision of the user (decision 1).

## The work in order

Each item lands with its docs (the [documentation plan](native-mobile-ui.md#the-documentation-plan)) and its test in the emulator. "Design" means a work item of `native-mobile-ui.md`.

### Phase 1: an app that ships

1. **Run on a device.** Install and start the three games and a sample app on an arm64 phone or tablet, and run the apps on the emulator image with 16 KB pages. This needs the user to connect a device with USB debugging on.
2. **Target SDK 36.** The back callback, the manifest attribute of games, and the tests of `tests/android-life.sh` with the new back.
3. **App icon.** `ztk bundle --icon FILE.png` for Android: an adaptive icon (a foreground, a background, and the monochrome layer of themed icons) at each density. An icon is a resource, so `ztk bundle` gains a writer of the resource table (`resources.arsc`).
4. **Project settings in the manifest.** The permissions of each capability and their usage texts, links and file types (intent filters), the display name, and the orientations, from the project file `ztk.app` of the `ztk init` work.
5. **The Android App Bundle.** `ztk bundle -o App.aab`: the manifest and the resource table in the protobuf form of a bundle, the `BundleConfig`, and the JAR signature of the upload key. Play App Signing then signs the APKs that Play sends. The upload stays the developer's step (the Play Console, or its API).
6. **Logs and crashes.** `puts` and the errors go to logcat already. A crash gives a tombstone with the stack of `libztk.so`; the bundle keeps the symbols of the library for the crash reports of the Play Console.

### Phase 2: native UI for real apps

7. **The call path and the first slice** (design items 4 and 6): calls from the interpreter thread to the main thread in batches, the native methods of `classes.dex` in `libztk.so`, and screens, a navigation stack with a `Toolbar` and the back gesture, a list, buttons, a switch, a text field, and a dialog, with the class and option names of `ztk::ios`.
8. **Lists, events, and data** (design items 2 and 5): a list with a data source in Tcl, sections, swipe actions, reorder, and an event when Back pops a screen. A screen scrolls when its column is longer than the screen.
9. **Dialogs, sheets, and menus** (design item 3): `AlertDialog`, a sheet from the bottom (a dialog at the bottom edge, since the framework has no bottom sheet), `PopupMenu`, and context menus.
10. **Tabs and large screens** (design items 5 and 7): tabs at the bottom, the menu of the toolbar, `SearchView`, and a layout in two panes (a list and its detail) on a tablet or an open foldable.
11. **Pickers:** `DatePickerDialog`, `TimePickerDialog`, and the photo picker of Android 13 (`MediaStore.ACTION_PICK_IMAGES`, no permission), with `ACTION_GET_CONTENT` before it. A picker returns its result to the activity, so it needs item 16.
12. **Tk inside native screens** (design item 10): a Tk canvas or frame as a `SurfaceView` of a screen. ztk#492 shows that native code draws in such a view among the views.

### Phase 3: the quality of Tk on Android

13. **Accessibility of Tk widgets** (design item 14): an `AccessibilityNodeProvider` (an abstract class, so a class of `classes.dex`) that gives TalkBack the tree of `src/a11y.zig` and acts on it.
14. **Text input:** a view of ztk that is a text editor for the input method (`onCreateInputConnection` and an `InputConnection`, classes of `classes.dex`): composition, corrections, swipe and voice typing, the selection handles, and the menu of copy and paste (`ActionMode`).
15. **Text of the system:** the fonts of Android through `AFontMatcher` of the NDK (API 29), for each family and each script, with the TrueType code of ztk. Roboto and the fonts of Chinese, Japanese, Korean, Arabic, and the other scripts then draw.
16. **Long press and pinch** (ztk#488), and the glow at the end of a scroll (`EdgeEffect`).

### Phase 4: the services of the phone

Each service is a capability of its own, off by default (rule 3 of ztcl), with its permission in the manifest from item 4.

17. **The activity of ztk:** `org.ztk.Activity`, a subclass of `NativeActivity` in `classes.dex`, for the result of another activity (`onActivityResult`), the result of a runtime permission (`onRequestPermissionsResult`), and a link that opens the app (`onNewIntent`). Items 11 and 18 to 23 need it.
18. **Files and sharing:** the documents of the Storage Access Framework (open, create, and a folder), the share sheet, a link in the browser, and the clipboard of Android.
19. **Notifications:** channels and local notifications, with the permission of Android 13. Push needs Firebase (phase 6).
20. **Photos and camera:** the photo picker (item 11), and a photo with the camera app (`ACTION_IMAGE_CAPTURE`, no permission).
21. **Location, sensors, and haptics:** `LocationManager`, `SensorManager`, and `VibrationEffect`, with their listeners in `classes.dex`.
22. **Keys and passwords:** the Android Keystore for keys, a store of secrets encrypted with a key of it, and passkeys through the Credential Manager of the framework (Android 14).
23. **Work in the background:** `JobScheduler`, with a `JobService` of `classes.dex`.

### Phase 5: the developer

24. **`ztk init --platforms android`** with a project that runs at once (the `ztk init` work of the Linux session).
25. **Reload with no reinstall:** `ztk --android --watch` pushes each changed script into the folder of the app (`run-as` of a debug app) and restarts the script.
26. **The debugger:** `ztcl debug` and its MCP tools attach to the app through `adb forward`.
27. **A sample app in the Play style,** built up by the articles of the docs, kept running by a test, and checked on a device.
28. **CI:** the tests of `tests/android-*.sh` in the emulator on the Linux runners of GitHub, which have KVM (decision 2).

### Phase 6: the libraries and the home screen

29. **Purchases and push** (decision 1): Google Play Billing and Firebase Cloud Messaging, if the user allows a library and a build of its dex.
30. **Widgets of the home screen:** an `AppWidgetProvider` (a receiver of `classes.dex`) with `RemoteViews`, from the framework, with the data that the script gives it.

### Each year

31. **The check of a new Android:** read the changes of the API and of the behavior when a release comes out, list the new and deprecated APIs that matter and the changes of the next target SDK, and add the work here. Each August, the target SDK follows the policy of Play.

## How we know it is done

- A sample app goes from `ztk init` to an `.aab` that the Play Console accepts on its internal test track, with one command for each step. The upload stays the developer's step.
- The sample app and the outliner run on a phone and a tablet with TalkBack on, and each screen can be used with TalkBack alone.
- Each native class and each service has its reference entry, its article, its pictures in light and dark, and its test in the emulator in CI.

## Decisions

The user decides these:

1. **APIs in libraries.** Purchases (Play Billing), push (Firebase), and the views of Material 3 live in libraries, outside the framework. The choices: (a) the framework only, and no purchases or push; (b) a library that the developer adds to the project, which `ztk bundle` turns into dex, so the build host of such an app needs a Java runtime and `d8`; (c) ztk writes its own client of the service, where the protocol is public. The plan keeps phase 6 last until this is decided.
2. **CI.** The emulator runs on the Linux runners of GitHub with KVM. The tests that need a device run by hand.
3. **The check with Play.** An upload to the internal test track proves item 5 and the definition of "ship". It needs parts that the user makes, because a session makes no account and no key there:
   - a Google Play developer account,
   - an app record for the id of the sample app,
   - an upload key, in a file that the session may use,
   - for an upload by a command, a service account with access to the Play Developer API.
4. **A device.** A phone or a tablet with USB debugging on, connected to this computer, for item 1. If Windows asks for a USB driver, the session names it and waits for the word of the user.
