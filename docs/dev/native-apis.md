# Native platform APIs: the design and the survey

This page is step 1 of #730: the survey of the native services of each platform, with the form, the command, the capability, and the priority of each service. The owner reads it before any code. The Mac session wrote the iOS and macOS columns, and the Windows session the Android and Windows columns. The Linux column comes after.

The request of the owner: an app on ztk has complete access to the native features of each platform, "integrated into Tk widgets where it makes sense, a generic api where it makes sense, and platform specific apis otherwise."

## Contents

- [The three forms](#the-three-forms)
- [What exists today](#what-exists-today)
- [The rules](#the-rules)
- [How ztk reaches the frameworks of Apple](#how-ztk-reaches-the-frameworks-of-apple)
- [Stage 2: Swift-only APIs, extensions, and the watch](#stage-2-swift-only-apis-extensions-and-the-watch)
- [The tree of names](#the-tree-of-names)
- [Device APIs on each platform](#device-apis-on-each-platform)
- [The survey](#the-survey)
- [Games and purchases first](#games-and-purchases-first)
- [Tests](#tests)
- [Decisions for the owner](#decisions-for-the-owner)

## The three forms

1. **In a Tk widget.** A native control or view becomes an option or a style of a Tk widget, as the native selection widgets of #719 and #720 do.
2. **A generic API.** A service that two or more platforms have gets one command set with the same names on each platform.
3. **A platform API.** A service of one platform only gets commands in the namespace of that platform: `ztk::ios::`, `ztk::android::`, `ztk::mac::`, `ztk::win::`, and `ztk::linux::`.

[platform-features.md](platform-features.md) already has the rule for the place of a command: a service that needs no window goes in ztcl (`ztcl::*`), so a script with no ztk can use it, and a service that needs a window, a view controller, or the event loop of ztk goes in ztk (`ztk::*`). This page keeps that rule. Most services of this page show a sheet or a dialog of the system, so most go in ztk.

## What exists today

Many services of the list of #730 already have a command. The survey marks them **has**, and the work for them is the missing platforms only.

| Service | Command | Capability | iOS | macOS | Android | Windows |
|---|---|---|---|---|---|---|
| Notifications (local) | `ztcl::notify` | `notify` | none | has (`UNUserNotificationCenter` in an app bundle) | none | has (a toast of WinRT) |
| Haptics, vibration, battery, network | `ztcl::device` | `device` | has | the network state only | has | none |
| Location, heading | `ztcl::location` | `location` | has | has | has | none |
| Motion sensors | `ztcl::motion` | `sensors` | has | none (no sensors) | has | none |
| Audio, audio session | `ztcl::audio` | `audio` | none: the ztk part of #1141 adds it | none: #1141 | none | has (WASAPI) |
| Keychain | `ztcl::mac::keychain` | `keychain` | none | has | none | `ztcl::win::credential` |
| Preferences | `ztcl::mac::defaults` | `defaults` | none | has | none | `ztcl::win::registry` |
| Open a link | `ztcl::open` | `launch` | has | has | none | has |
| Photo picker | `ztk::ios::photos` | none: the picker runs in a process of iOS | has | — | none | — |
| Native views of UIKit | `ztk::ios::*` ([native-mobile-ui.md](native-mobile-ui.md)) | none | has | — | has as `ztk::android::*` | — |
| Tray, Dock badge, Dock menu | `ztk::tray`, `ztk::taskbar`, `ztk::mac::dockmenu` | none | — | has | — | has: the tray and the taskbar (progress, badge, flash) |
| File dialogs | `tk_getOpenFile` and the others | `file` | has | has | none | has |
| A test for a feature | `ztk::has NAME`, `ztcl::has NAME` | none | has | has | has | has |

The test for a feature already exists as `ztk::has`. #730 writes `ztk::have`. This design keeps `ztk::has`, with a new name for each new service.

## The rules

These are the rules of #730, with the details that the survey needs.

- **A capability for each service.** Each service is off by default, and only the embedder or the project file turns it on (`ztk bundle --allow NAME`, `allow` of the project file). A script with no capability stays deterministic (ztcl rule 3).
- **A clear error and a test.** On a platform with no backend, a command gives the error `"ztk::NAME" is not available on PLATFORM`, and `ztk::has NAME` gives 0. A service that the platform has but the app lacks, such as a missing entitlement or a missing key in `Info.plist`, gives its own error with the name of the entitlement or the key.
- **The keys and the entitlements.** `ztk bundle` writes the keys of `Info.plist` and the entitlements that a capability needs, or asks for the text of a key with `--ios-plist`, as it does for location today. A capability that needs an entitlement also needs a signing profile with it, so the bundle step checks the profile and names the missing entitlement.
- **No dependency.** The system frameworks only.
- **A page, a reference entry, and a test** with each command.
- **Results come in callbacks.** A service that waits for the user or the network (a purchase, a sign-in, a leaderboard) takes `-command` and calls it with a dict, as `ztcl::location get` does. No command blocks the event loop.

## How ztk reaches the frameworks of Apple

ztk calls UIKit and AppKit through the Objective-C runtime (`objc_msgSend`), with no Objective-C or Swift source ([native-mobile-ui.md](native-mobile-ui.md)). Blocks, delegates, and run-time classes already work. So the limit of this survey is: **an API that has an Objective-C interface is in reach, and an API that is Swift only is out of reach.** The survey marks each API with one of these:

- **ObjC**: an Objective-C class or C function. In reach.
- **ObjC, deprecated**: in reach, but Apple marks it deprecated in favor of a Swift API. It still works on the current systems.
- **Swift only**: out of reach with `objc_msgSend`. It needs Swift code: see [Stage 2](#stage-2-swift-only-apis-extensions-and-the-watch).

The two that matter most:

- **StoreKit.** StoreKit 2 (`Product`, `Transaction`, `AppStore`) is Swift only. StoreKit 1 (`SKProductsRequest`, `SKPaymentQueue`, `SKPaymentTransactionObserver`, the receipt in `appStoreReceiptURL`) is Objective-C, and Apple marked its main classes deprecated in iOS 18 and macOS 15. It still sells products and subscriptions and restores them. So `ztk::store::` can be built on StoreKit 1 today. The risk is a future iOS that removes it. See the decisions.
- **Widgets of the home screen, Live Activities, App Intents, and the apps of the watch** (WidgetKit, ActivityKit, App Intents, SwiftUI on watchOS) are Swift only, and each runs in a binary of its own in the bundle: an app extension, or the watch app. They are in scope, with the plan of the next section. Home screen quick actions (`UIApplicationShortcutItem`) and the link to the watch (WatchConnectivity `WCSession`) are Objective-C.

## Stage 2: Swift-only APIs, extensions, and the watch

The owner put these in scope, as a later stage (2026-12-02): widgets of the home screen, Live Activities, App Intents, and the APIs of the watch. Stage 1 has no Swift: each API of stage 1 goes through the Objective-C runtime, and purchases use StoreKit 1. They need two things that ztk does not have yet: Swift code, and more than one binary in a bundle.

**Swift code with no Xcode for the user.** The proposal is a Swift layer that ztk builds once, in its own release CI on the macOS runners, which have Xcode. The user of `ztk bundle` needs no Xcode:

- **A static library** (`libztkswift.a`, one for the device and one for the Simulator) with C entry points (`@_cdecl`) for the Swift-only APIs that the app calls: ActivityKit (start, update, and end a Live Activity), `WidgetCenter.reloadTimelines`, and StoreKit 2 in place of StoreKit 1 when stage 2 comes. ztk links it like any static library. The Swift runtime is part of iOS, so the app carries no runtime.
- **Generic extensions**, built and kept as binaries in the release: a widget extension and a watch app. `ztk bundle` copies each one into the bundle, writes its `Info.plist` with the identifiers of the app, and signs it with the entitlements of the app.

**The data path.** An extension runs in its own process, with no Tcl and no ztk. So the script describes the content, and the generic extension shows it:

- The app and its extensions share an App Group container (the entitlement `com.apple.security.application-groups`).
- `ztk::app::widget set KIND DATA` writes a small description of the widget there (rows of text, a gauge, a picture that ztk draws with `ztk snapshot`, a link back into the app), and calls `reloadTimelines`. The generic widget reads it and draws it with SwiftUI. A timeline is a list of such descriptions with their times.
- A Live Activity uses the same description for the Lock Screen and the Dynamic Island, through the library.
- A tap on a widget or an activity opens the app with a URL, which comes to the script as the event `<<OpenURL>>`.

**App Intents.** The compiler extracts the metadata of App Intents at build time, so a script cannot add a new intent type at run time. The library has a fixed set of generic intents: "open the app at a place" and "run an action", with the name of the action as an entity whose list of values the script gives (an `AppEntity` with a query). Siri, Shortcuts, Spotlight, and the action button then reach the actions of the script. The phrases of App Shortcuts are also fixed at build time, so they use the generic names, with the name of the app.

**The watch.** Three levels, in order of cost:

1. **The link** from the phone app to the watch: WatchConnectivity `WCSession` (Objective-C, in reach now): send a dict, the application context, and files. `ztcl::watch` is taken by a module of ztcl, so the name is `ztk::wear` (open, see the decisions).
2. **A generic watch app**, built in the release as the widget is: it shows the descriptions that the phone app sends (the same format as a widget), has buttons that send an action back to the script, and has complications from the same descriptions through WidgetKit on watchOS.
3. **ztk on the watch**: Tcl and the Tk widgets in the watch app itself, with the CPU renderer drawing into an image of the SwiftUI view. This needs a watchOS target in the build, and a check of the memory and the power of a watch first. It comes after 1 and 2.

**The bundle.** `ztk bundle` then writes a bundle with `PlugIns/` (the widget extension) and `Watch/` (the watch app). Each part has its own bundle identifier, its own provisioning profile, and its own entitlements, so the signing step takes one profile for each part.

The Android columns have the same split. Widgets of the home screen there (`AppWidgetProvider`, `RemoteViews`) are Java, which the dex of ztk can reach, and Wear OS is a separate app.

## The tree of names

The owner decided on 2026-12-02 to put native services in groups ("we will be adding more APIs pretty much forever"). This section gives the tree, the rule for a new API, and the check that keeps the top level small.

### One tree in two prefixes

ztk and ztcl share one tree of group names. The prefix says whether a command needs a window:

- `ztk::GROUP::` holds the commands that show a view, a sheet, or a dialog of the system, or that need the event loop of ztk.
- `ztcl::GROUP::` holds the commands that need no window, so a script with no ztk can use them, as the existing rule of [platform-features.md](platform-features.md) says.

A script in ztk sees both prefixes. One group name means the same area in both, so `ztk::media::camera` (with a preview view) and `ztcl::media::microphone` (no view) are in the same group.

### The groups

| Group | Purpose, in one sentence |
|---|---|
| `games` | The services of a game: the loop, the controllers, the players, the leaderboards, the achievements, the saves, and the haptics of a controller. |
| `store` | Selling in the store of the platform: products, purchases, subscriptions, receipts, the review prompt, and the page of the app. |
| `notify` | Messages to the user outside the window: local and push notifications and the badge of the app. |
| `share` | Data that goes between the app and other apps by a choice of the user: the share sheet, open-in, and the pickers of contacts and documents. |
| `auth` | Who the user is: sign-in with a platform or web account, passkeys, biometrics, and the keychain. |
| `media` | Pictures and sound in and out: the camera, the microphone, speech, text to speech, now playing, and video. |
| `sensors` | What the device measures about the world: location, motion, heading, and light. |
| `device` | Hardware that the app talks to: Bluetooth, USB, serial, HID, MIDI, NFC, printers, the network services, the battery, and haptics of the device. |
| `cloud` | Data of the user that the platform syncs: key-value storage and documents. |
| `app` | The presence of the app in the system: widgets of the home screen, intents and shortcuts, links into the app, and background tasks. |
| `desktop` | The desktop shell: the tray, the taskbar and the Dock, global shortcuts, and recent documents. |
| `wear` | The watch: the link to the watch app and the watch app itself. |
| `dev` | Tools for the developer and for tests: the debug panel, input injection, the widget tree, snapshots, and the test clock. |
| `ios`, `android`, `macos`, `windows`, `linux` | What exists on one platform only. |

A group does not become a second top level: a new group needs the decision of the owner and a row in this table. Inside a group, each service is one ensemble.

### The rule for a new API

A contributor places a new API with these questions, in order:

1. **Is it a control or a view that a Tk widget already is, such as a picker or a selection list?** Then it is an option or a style of that widget (form 1), as #719 and #720 do. No new command.
2. **Do two or more platforms have it?** Then it is a generic command in the group of its purpose (form 2). Pick the group from the table above by its purpose. If no group fits, ask the owner for a new group; do not add a top-level name.
3. **Does one platform only have it?** Then it goes in that platform's group (form 3): `ztk::ios::`, `ztk::macos::`, and so on.
4. **Does it need a window?** Then the prefix is `ztk::`, else `ztcl::`.

The generic and platform commands have a fixed relation: the generic command covers what two or more platforms share. The platform group holds only the rest, as extra commands or extra options, never a second way to do what the generic command does. When a third platform gains a platform-only API, it moves to the generic group in the next beta.

### Names

- **One pattern:** `PREFIX::GROUP::SERVICE VERB ?ARG ...? ?-OPTION VALUE ...?`. The service is a noun in the singular (`leaderboard`, `purchase`, `camera`), and the verb is a subcommand.
- **The same verbs across groups:** `list`, `get`, `set`, `show`, `request` (asks the user or the system, with `-command`), `watch` and `unwatch` (events over time), `open` and `close` (a connection or a session), `send` (data out), and `has` (a test).
- **The same results:** a result that comes later goes to `-command` as a dict. An error has the code `ZTK GROUP SERVICE REASON`, such as `ZTK STORE PURCHASE CANCELLED`.
- **The same commands as `web::`:** a device service that has a Web API uses the subcommands and the dict keys of the `web::` group of ztcl, so one script runs on the web and on native (see the next section).

### Capabilities

The capability of a service follows from its group and service: `GROUP` for a small group, or `GROUP.SERVICE` where a group has services of different risk. For example `store`, `games`, `device.bluetooth`, `device.usb`, `media.camera`, `media.microphone`, `sensors.location`. `ztk::has GROUP::SERVICE` tests a service.

The capabilities of today (`location`, `sensors`, `audio`, `device`, `notify`, `keychain`) keep their names, and each one maps to its group in the table of today below.

### The top level of today

The audit of each name at the top level of `ztk::` today:

| Today | Proposed | Reason |
|---|---|---|
| `ztk::style`, `ztk::class`, `ztk::animate`, `ztk::flex`, `ztk::tooltip`, `ztk::toast`, `ztk::terminal`, `ztk::dnd` | stay | The toolkit itself: styles, layout, motion, and widgets that every app uses. These are the allowed top-level names. |
| `ztk::has` | stays | The test for every group. |
| `ztk::limit`, `ztk::wasm` | stay | They extend the interpreter of the app, not a platform service. |
| `ztk::game` | `ztk::games::loop` | Decided by the owner: the loop goes in the games group. |
| `ztk::tray`, `ztk::taskbar`, `ztk::hotkey`, `ztk::recent` | `ztk::desktop::tray`, `::taskbar`, `::hotkey`, `::recent` | The desktop shell. |
| `ztk::debug`, `ztk::inject`, `ztk::tree`, `ztk::snapshot`, `ztk::clock` | `ztk::dev::debug`, `::inject`, `::tree`, `::snapshot`, `::clock` | Tools for the developer and tests, not for an app's users. |
| `ztk::mac`, `ztk::win` | `ztk::macos::`, `ztk::windows::` | The names of the platform groups, as `ios` and `android`. |
| `ztk::ios`, `ztk::android` | stay | Platform groups. |
| `ztk::priv` | stays | Internal; no page, and the check allows it. |

The moves go in during the beta, with no alias and one line in the changelog, as the owner decided. Each move is one PR with its pages, its reference entries, the examples, the site, and the tests.

### The check in CI

`tools/check-toplevel.tcl` lists each command and namespace right under `ztk::` in a `ztk --headless` run and compares the list with `tools/toplevel-allowed.txt`: the stay names of the table above and the group names. A new name fails CI with a message that points to the rule for a new API. A new group is a new line in that file, in the PR that the owner approves.

The check is cheap (one run of the program, a sorted list) and it is the only thing that keeps the top level from growing again, so the recommendation is to add it with the first move.

## Device APIs on each platform

The owner decided on 2026-12-02 that the device APIs are generic groups with a backend on each native platform, and that Linux is a full target. One row for each service, one column for each platform. The commands are the same on each platform, and where a Web API exists they are the commands of the `web::` group of ztcl (`web::bluetooth`, `web::usb`, `web::serial`, `web::hid`, `web::midi`, `web::gamepad`), so one script runs on the web and on native. Each service is a capability that is off by default. Rule 7 applies: a backend talks to the platform API or the kernel directly, or through D-Bus, and a new library needs the approval of the owner.

| Service | Command | Capability | Linux | macOS | Windows | iOS | Android | Web |
|---|---|---|---|---|---|---|---|---|
| Bluetooth LE | `ztcl::device::bluetooth` | `device.bluetooth` | BlueZ over D-Bus (`org.bluez`, GATT) | CoreBluetooth | WinRT `Windows.Devices.Bluetooth` | CoreBluetooth | `android.bluetooth.le` | Web Bluetooth |
| Bluetooth classic (serial port profile) | `ztcl::device::bluetooth` with `-classic` | `device.bluetooth` | BlueZ `Profile1` and RFCOMM sockets | IOBluetooth | WinRT `RfcommDeviceService` | none: iOS gives classic only to MFi accessories | `BluetoothSocket` | none |
| USB | `ztcl::device::usb` | `device.usb` | usbfs (`/dev/bus/usb`) | IOKit `IOUSBHost` | WinUSB | none: no general USB access for apps | `android.hardware.usb` | WebUSB |
| Serial | `ztcl::device::serial` | `device.serial` | termios on `/dev/tty*` | termios on `/dev/cu.*` | COM ports (`CreateFile`, `SetCommState`) | none | USB CDC-ACM through `android.hardware.usb` | Web Serial |
| HID | `ztcl::device::hid` | `device.hid` | hidraw | IOKit `IOHIDManager` | `hid.dll` and SetupAPI | none | USB HID through `android.hardware.usb` | WebHID |
| MIDI | `ztcl::device::midi` | `device.midi` | ALSA sequencer (`/dev/snd/seq`) | CoreMIDI | Windows MIDI Services, else WinMM | CoreMIDI | `android.media.midi` | Web MIDI |
| NFC | `ztk::device::nfc` | `device.nfc` | neard over D-Bus | none: no NFC reader API | WinRT `Windows.Devices.SmartCards` for readers | CoreNFC (a sheet of the system) | `android.nfc` | Web NFC (Chrome on Android) |
| Game controllers | `ztk::games::controller` | `games` | evdev (`/dev/input/event*`) | GameController | `Windows.Gaming.Input` | GameController | `InputDevice` events | Gamepad API |
| Camera | `ztk::media::camera` | `media.camera` | V4L2, or the camera portal of PipeWire | AVFoundation | Media Foundation | AVFoundation | Camera2 | `getUserMedia` |
| Microphone | `ztcl::media::microphone` | `media.microphone` | PipeWire, else ALSA | Core Audio | WASAPI | AVAudioEngine | AAudio | `getUserMedia` |
| Location | `ztcl::sensors::location` (today `ztcl::location`) | `location` | GeoClue over D-Bus | CoreLocation (has) | `Windows.Devices.Geolocation` | CoreLocation (has) | `LocationManager` | Geolocation |
| Motion and other sensors | `ztcl::sensors::motion` (today `ztcl::motion`) | `sensors` | iio-sensor-proxy over D-Bus | none for most Macs | `Windows.Devices.Sensors` | CoreMotion (has) | `SensorManager` | DeviceMotion, Generic Sensor |
| Printers | `ztk::device::printer` | `device.print` | IPP to CUPS over its socket | the print panel of AppKit | the print dialog and spooler of Win32 | `UIPrintInteractionController` | `PrintManager` | `window.print` |
| Network services (mDNS, DNS-SD) | `ztcl::device::services` | `device.services` | Avahi over D-Bus | `dns_sd` | `DnsServiceBrowse` | `dns_sd` (needs `NSBonjourServices`) | `NsdManager` | none |
| Wi-Fi state | `ztcl::device::wifi` | `device` | NetworkManager over D-Bus | CoreWLAN | WLAN API | the name of the network only, with location | `WifiManager` | Network Information (partial) |

"none" means the platform gives an app no API for it. `ztk::has` gives 0 there, and the command gives the error of the rules above.

## The survey

The columns:

- **Form**: widget (W), generic (G), or platform (P).
- **Command**: the proposed name. A name in a `ztcl::` namespace needs no window.
- **Capability**: the proposed name for `--allow`. "—" is none: the service only shows a view, and the user picks what leaves the app.
- **iOS**, **macOS**: the framework and the class, and the reach (ObjC, deprecated, Swift only).
- **Needs**: an entitlement, a key of `Info.plist`, or a setup outside the app.
- **P**: the priority. P1 is the first issues (games and purchases, as #730 asks). P2 is the next. P3 is later or on request.
- **Android**, **Windows**, **Linux**: the API and its reach, as for iOS and macOS: Java (through JNI from the dex of ztk), C (the NDK), Win32, COM, or WinRT. A library outside the system (Play services, Firebase, the GDK, the Windows App SDK) is named as a dependency: rule 7 needs the approval of the owner for it. The Linux column comes later.

### Games

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Player sign-in | G | `ztk::games::players request` | `games` | GameKit `GKLocalPlayer.authenticateHandler`, which can give a view controller to show (ObjC) | GameKit, the same, with an `NSViewController` (ObjC) | the entitlement `com.apple.developer.game-center`; the app in App Store Connect | P1 | Play Games Services v2 `GamesSignInClient` `isAuthenticated`, `signIn` (Java; the library `play-services-games-v2`, a dependency for the owner); the game in the Play Console | Xbox services: `XUserAddAsync` of the GDK (a library outside the SDK); a title in Partner Center | |
| Leaderboards | G | `ztk::games::leaderboard send`, `ztk::games::leaderboard get` | `games` | `GKLeaderboard` `submitScore:…`, `loadEntriesForPlayerScope:…` (ObjC) | the same (ObjC) | the leaderboards in App Store Connect | P1 | `LeaderboardsClient` `submitScore`, `loadPlayerCenteredScores` (Java, Play Games) | Xbox services leaderboards and stats (GDK) | |
| Achievements | G | `ztk::games::achievement send` | `games` | `GKAchievement` `reportAchievements:…` (ObjC) | the same (ObjC) | the achievements in App Store Connect | P1 | `AchievementsClient` `unlock`, `increment` (Java, Play Games) | Xbox services achievements (GDK) | |
| The Game Center views | G | `ztk::games::players show leaderboards\|achievements\|dashboard` | `games` | `GKGameCenterViewController` (ObjC); the access point `GKAccessPoint` (ObjC) | the same (ObjC) | | P1 | `getAllLeaderboardsIntent`, `getAchievementsIntent`: an Intent to start (Java, Play Games) | the title-callable UI `XGameUi` of the GDK | |
| Saved games | G | `ztk::games::save set`, `ztk::games::save get` | `games` | `GKSavedGame`, `GKLocalPlayer` `saveGameData:…` (ObjC) | the same (ObjC) | iCloud on for the app | P2 | `SnapshotsClient` (Java, Play Games) | connected storage `XGameSave` of the GDK | |
| Game controllers | G, and Tk events | `ztk::games::controller`, and the events `<<ControllerButton>>`, `<<ControllerAxis>>` | — | GameController `GCController`, `GCExtendedGamepad` (ObjC) | the same (ObjC) | | P1 | the gamepad events of the native activity (`AInputEvent` of `SOURCE_GAMEPAD`, C); `InputDevice` for the names (Java) | `Windows.Gaming.Input.Gamepad` (WinRT), else XInput (Win32) | |
| Controller haptics, lights | G | `ztk::games::haptic send`, `ztk::games::controller set -light` | — | `GCController.haptics` with Core Haptics, `GCDeviceLight` (ObjC) | the same (ObjC) | | P3 | `InputDevice.getVibratorManager`, `getLightsManager`, API 31 (Java) | `Gamepad.Vibration` with the trigger motors (WinRT); no lights | |
| Haptics of the device | G | `ztcl::device haptic` (has on iOS) | `device` | has | `NSHapticFeedbackManager` of a Force Touch trackpad (ObjC) | | P3 | has (`Vibrator`) | none on most PCs | |

The owner decided the games group on 2026-12-02: `ztk::games::loop` (today `ztk::game`, the ensemble of 2D games of [game-apis.md](game-apis.md): the loop, the sprites, and the input actions), `ztk::games::controller`, `ztk::games::players`, `ztk::games::leaderboard`, `ztk::games::achievement`, `ztk::games::save`, and `ztk::games::haptic`, on Game Center and on Play Games. The controller is input, so it comes as Tk events and maps to the input actions of `ztk::games::loop`.

### Purchases and the store

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Products | G | `ztk::store::product get IDS -command` | `store` | StoreKit 1 `SKProductsRequest` (ObjC, deprecated); StoreKit 2 `Product.products(for:)` (Swift only) | the same | the products in App Store Connect; a paid apps agreement | P1 | Play Billing `BillingClient.queryProductDetailsAsync` (Java; the Play Billing Library, a dependency for the owner); the products in the Play Console | `Windows.Services.Store.StoreContext.GetStoreProductsAsync` (WinRT); a package of the Microsoft Store | |
| Buy | G | `ztk::store::purchase request ID -command` | `store` | `SKPaymentQueue addPayment:` and an observer of the transactions (ObjC, deprecated) | the same | the same | P1 | `BillingClient.launchBillingFlow`, a `PurchasesUpdatedListener`, and `acknowledgePurchase` within 3 days (Java) | `StoreContext.RequestPurchaseAsync` (WinRT), with the window through `IInitializeWithWindow` | |
| Subscriptions | G | `ztk::store::purchase request`, and the state in `ztk::store::purchase list` | `store` | StoreKit 1, the same classes (ObjC, deprecated) | the same | the subscription groups in App Store Connect | P1 | Play Billing, the same, with products of the type `subs` and their offers (Java) | `StoreContext`, with add-ons of the type subscription (WinRT) | |
| Restore | G | `ztk::store::purchase restore -command` | `store` | `SKPaymentQueue restoreCompletedTransactions` (ObjC, deprecated) | the same | | P1 | `BillingClient.queryPurchasesAsync` (Java): Play has no restore step, the list is the state | `StoreContext.GetUserCollectionAsync`, `GetAppLicenseAsync` (WinRT) | |
| Receipt | G | `ztk::store::receipt get` | `store` | `NSBundle.appStoreReceiptURL` (ObjC, deprecated); the signed transactions of StoreKit 2 (Swift only) | the same | a server to check it, or a check on the device | P2 | the purchase token and the signed JSON of `Purchase` (Java); a server checks it with the Play Developer API | `StoreContext.GetCustomerPurchaseIdAsync` (WinRT) for the Store collection API of a server | |
| Review prompt | G | `ztk::store::review request` | `store` | `SKStoreReviewController requestReviewInScene:` (ObjC, deprecated in iOS 18); `AppStore.requestReview` (Swift only) | `SKStoreReviewController requestReview` (ObjC) | | P2 | Play In-App Review `ReviewManager.requestReviewFlow` (Java; the Play Core library, a dependency) | `StoreContext.RequestRateAndReviewAppAsync` (WinRT) | |
| The page of the app in the store | G | `ztk::store::page show ID` | `store` | `SKStoreProductViewController` (ObjC) | — (open the URL with `ztcl::open`) | | P3 | — (open `market://details?id=` with `ztcl::open`) | — (open `ms-windows-store://pdp/?ProductId=` with `ztcl::open`) | |

### Notifications and the background

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Local notifications | G | `ztcl::notify` (has on macOS) | `notify` | `UNUserNotificationCenter` (ObjC): the iOS host of `notify_host` | has | the permission of the user | P2 | `NotificationManager` with a channel (Java); the permission `POST_NOTIFICATIONS` from API 33 | has (a toast of WinRT) | |
| Push notifications | G | `ztk::notify::push request -command`, the event `<<Push>>` | `push` | `UIApplication registerForRemoteNotifications` and the delegate methods (ObjC) | `NSApplication registerForRemoteNotifications` (ObjC) | the entitlement `aps-environment`; a push server and an APNs key | P2 | Firebase Cloud Messaging (a library of Google, a dependency for the owner): Android has no push API without it | WNS `PushNotificationChannelManager` (WinRT); a packaged app with an identity of Partner Center | |
| Badge of the app | G | `ztk::notify::badge set` (today `ztk::taskbar badge` on macOS) | `notify` | `UNUserNotificationCenter setBadgeCount:` (ObjC) | has | the permission of notifications on iOS | P2 | the dot of a notification channel, `setShowBadge` (Java); most launchers show no count | has as the overlay icon of `ztk::taskbar badge`; `BadgeUpdateManager` (WinRT) for the tile of a packaged app | |
| Background tasks | G | `ztk::app::background request refresh\|processing -command` | `background` | BackgroundTasks `BGTaskScheduler` (ObjC) | — (an app keeps running; `NSBackgroundActivityScheduler` for a timer) | `BGTaskSchedulerPermittedIdentifiers` and `UIBackgroundModes` in `Info.plist` | P3 | `JobScheduler` (Java) | — (an app keeps running; `BackgroundTaskBuilder` for a packaged app) | |
| Audio in the background | — | `ztcl::audio` with `allow audio` | `audio` | the key `UIBackgroundModes audio` (#1141) | — | | P1 (#1141) | a foreground service of the type `mediaPlayback` (Java), with `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | — | |

### Sign-in, secrets, and biometrics

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Sign in with Apple | P | `ztk::auth::signin request -provider apple -command` | `signin` | AuthenticationServices `ASAuthorizationAppleIDProvider`, `ASAuthorizationController` (ObjC) | the same (ObjC) | the entitlement `com.apple.developer.applesignin` | P2 | — (the web flow of Apple, through the OAuth row) | — (the same) | |
| Sign in with a web account (OAuth) | G | `ztk::auth::signin request -provider web -url URL -scheme NAME -command` | `signin` | `ASWebAuthenticationSession` (ObjC) | the same (ObjC) | the URL scheme of the app | P2 | the browser through an `ACTION_VIEW` Intent, and an intent filter of the redirect scheme (Java); Custom Tabs need the library androidx.browser | `WebAuthenticationBroker` for a packaged app (WinRT); else the browser with a loopback redirect (RFC 8252) | |
| Passkeys | G | `ztk::auth::passkey request` | `signin` | `ASAuthorizationPlatformPublicKeyCredentialProvider` (ObjC) | the same (ObjC) | the entitlement of associated domains; a file on the web server | P3 | Credential Manager `androidx.credentials` (Java; a Jetpack library, a dependency); a Digital Asset Links file on the web server | `webauthn.dll` `WebAuthNAuthenticatorGetAssertion` (Win32) | |
| Keychain | G | `ztcl::auth::keychain` (today `ztcl::mac::keychain` on macOS) | `keychain` | Security `SecItemAdd` and the others (C) | has | | P2 | Android Keystore (`KeyStore` `AndroidKeyStore`) for a key that encrypts a file (Java) | has as `ztcl::win::credential` (Credential Manager) | |
| Biometrics | G | `ztk::auth::biometric request REASON -command` | `biometric` | LocalAuthentication `LAContext evaluatePolicy:…` (ObjC) | the same (ObjC) | `NSFaceIDUsageDescription` in `Info.plist` | P2 | `BiometricPrompt` of `android.hardware.biometrics`, API 28 (Java) | Windows Hello `UserConsentVerifier` (WinRT), with the window through `IUserConsentVerifierInterop` | |

### Sharing, files, and personal data

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Share sheet | G | `ztk::share::sheet show -text -url -file -parent -command` (ztk#903) | none: the user picks each share; `-file` needs `file` | `UIActivityViewController` (ObjC) | `NSSharingServicePicker` (ObjC) | | P2 | `ACTION_SEND` with `Intent.createChooser` (Java); a file goes as a content URI of a `FileProvider` | `DataTransferManager` through `IDataTransferManagerInterop.ShowShareUIForWindow` (WinRT) | |
| Open a file in another app | G | `ztk::share::file open FILE` | `share` | `UIDocumentInteractionController` (ObjC) | `ztcl::open` (has) | | P3 | `ACTION_VIEW` with a content URI of a `FileProvider` (Java) | has as `ztcl::open` (`ShellExecuteExW`); `SHOpenWithDialog` for the choice of the app (Win32) | |
| Document picker | W | `tk_getOpenFile`, `tk_getSaveFile`, `tk_chooseDirectory` | `file` | `UIDocumentPickerViewController` (ObjC); has for open | `NSOpenPanel` (has) | | P2: save and folders on iOS | the Storage Access Framework: `ACTION_OPEN_DOCUMENT`, `ACTION_CREATE_DOCUMENT`, `ACTION_OPEN_DOCUMENT_TREE` (Java) | has (`IFileOpenDialog`, `IFileSaveDialog`) | |
| Photo picker | P | `ztk::ios::photos` (has) | — | has | `PHPickerViewController` on macOS 13 (ObjC) | | P3 | the Photo Picker `ACTION_PICK_IMAGES`, API 33 and the backport of Play services (Java): `ztk::android::photos` | — (the file dialog) | |
| Camera | G | `ztk::media::camera request photo\|video -command` | `camera` | `UIImagePickerController` with the source camera (ObjC); AVFoundation `AVCaptureSession` for a live view (ObjC) | `AVCaptureSession` (ObjC) | `NSCameraUsageDescription`, and `NSMicrophoneUsageDescription` for video | P2 | `ACTION_IMAGE_CAPTURE`, `ACTION_VIDEO_CAPTURE` (Java); `ACameraManager` of the NDK for a live view (C); the permission `CAMERA` | `CameraCaptureUI` (WinRT); Media Foundation `IMFCaptureEngine` for a live view (COM) | |
| Contacts picker | G | `ztk::share::contact request -command` | — | ContactsUI `CNContactPickerViewController` (ObjC) | `CNContactPicker` (ObjC) | | P3 | `ACTION_PICK` with `ContactsContract.Contacts.CONTENT_URI` (Java) | `Windows.ApplicationModel.Contacts.ContactPicker` (WinRT; a packaged app) | |
| Contacts store | G | `ztcl::share::contacts` | `contacts` | Contacts `CNContactStore` (ObjC) | the same (ObjC) | `NSContactsUsageDescription` | P3 | the provider `ContactsContract` (Java); `READ_CONTACTS` | `ContactManager.RequestStoreAsync` (WinRT; a packaged app with the capability contacts) | |
| Calendar and reminders | G | `ztcl::share::calendar` | `calendar` | EventKit `EKEventStore` (ObjC); EventKitUI for the editor (ObjC) | EventKit (ObjC) | `NSCalendarsFullAccessUsageDescription`, `NSRemindersFullAccessUsageDescription` | P3 | the provider `CalendarContract` (Java); `READ_CALENDAR`, `WRITE_CALENDAR` | `AppointmentManager` (WinRT; a packaged app) | |

### Sensors, radios, and place

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Location | G | `ztcl::location` (has) | `location` | has | has (mostly from Wi-Fi) | | — | has | `Windows.Devices.Geolocation.Geolocator` (WinRT); the location switch of Settings | |
| Motion | G | `ztcl::motion` (has) | `sensors` | has | — | | — | has | `Windows.Devices.Sensors` (WinRT): tablets only | |
| Bluetooth LE | G | `ztcl::device::bluetooth` | `bluetooth` | CoreBluetooth `CBCentralManager` (ObjC) | the same (ObjC) | `NSBluetoothAlwaysUsageDescription` | P2 | `BluetoothLeScanner`, `BluetoothGatt` (Java); `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT` | `Windows.Devices.Bluetooth` (WinRT) | |
| NFC | G | `ztk::device::nfc request -command` | `nfc` | CoreNFC `NFCNDEFReaderSession` (ObjC); no NFC on an iPad | — | the entitlement `com.apple.developer.nfc.readersession.formats`; `NFCReaderUsageDescription` | P3 | `NfcAdapter.enableReaderMode` (Java); the permission `NFC` | PC/SC readers: `winscard.dll` (Win32) or `Windows.Devices.SmartCards` (WinRT) | |
| Maps | W | a map view: a widget (form 1) | — | MapKit `MKMapView` (ObjC) | the same (ObjC) | | P3 | the Maps SDK of Google (a library with an API key, a dependency for the owner) | none: the map control of UWP is retired | |

### Media and speech

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Audio, audio session, interruptions | G | `ztcl::audio` (#1141) | `audio` | `AVAudioSession`, Core Audio (ObjC, C) | Core Audio (C) | | P1 (#1141) | AAudio of the NDK (C); the audio focus of `AudioManager` for interruptions (Java) | has (WASAPI) | |
| Now playing, remote commands | G | `ztcl::media::nowplaying set`, the events of the lock screen | `audio` | MediaPlayer `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter` (ObjC) | the same (ObjC) | `UIBackgroundModes audio` | P2 | `MediaSession` with a notification of the media style (Java) | `SystemMediaTransportControls` through `ISystemMediaTransportControlsInterop` (WinRT) | |
| Text to speech | G | `ztcl::media::speech send TEXT` | `audio` | AVFoundation `AVSpeechSynthesizer` (ObjC) | the same (ObjC) | | P2 | `android.speech.tts.TextToSpeech` (Java) | `Windows.Media.SpeechSynthesis` (WinRT), or SAPI `ISpVoice` (COM) | |
| Speech to text | G | `ztk::media::speech request -command` | `speech` | Speech `SFSpeechRecognizer` (ObjC) | the same (ObjC) | `NSSpeechRecognitionUsageDescription`, `NSMicrophoneUsageDescription` | P3 | `SpeechRecognizer` (Java); `RECORD_AUDIO` | `Windows.Media.SpeechRecognition` (WinRT), or SAPI (COM) | |
| Video playback | W | a video player view | `audio` | AVKit `AVPlayerViewController` (ObjC) | `AVPlayerView` (ObjC) | | P3 | `MediaPlayer` on a `SurfaceView` (Java), or `AMediaCodec` of the NDK (C) | Media Foundation `IMFMediaEngine` (COM) | |

### Cloud and app links

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Cloud key-value store | G | `ztcl::cloud::store get\|set\|watch` | `cloud` | `NSUbiquitousKeyValueStore` (ObjC) | the same (ObjC) | the iCloud entitlement with key-value storage | P2 | none with live sync: the key-value backup of `BackupAgent` (Java) | none: Windows 11 has no roaming of `ApplicationData` | |
| Cloud documents | G | a folder for `file` | `cloud`, `file` | `NSFileManager URLForUbiquityContainerIdentifier:` (ObjC) | the same (ObjC) | the iCloud entitlement with a container | P3 | the providers of the Storage Access Framework (Drive and others), through the picker | the folder of OneDrive, a folder for `file` | |
| Universal links, URL schemes | G | `ztk::app::links`, and the event `<<OpenURL>>` with the URL | — | the delegate of the scene, `NSUserActivity` (ObjC) | `application:openURLs:` (ObjC) | the entitlement of associated domains, or `CFBundleURLTypes` | P2 | App Links: an intent filter with `autoVerify`, and `assetlinks.json` on the web server; the Intent of the activity (Java) | a URL scheme under `HKCU\Software\Classes` (Win32), or the protocol of the manifest of a packaged app | |
| Quick actions of the icon | P | `ztk::app::shortcuts set` | — | `UIApplicationShortcutItem` (ObjC) | the Dock menu (has) | | P3 | `ShortcutManager`, API 25 (Java) | the jump list `ICustomDestinationList` (COM) | |
| Widgets of the home screen | G | `ztk::app::widget set\|reload` | `widgets` | WidgetKit (Swift only): the generic widget extension | WidgetKit on macOS 14 (Swift only) | an App Group | P2 | `AppWidgetProvider` with `RemoteViews` (Java, in the dex of ztk) | the widget board of Windows 11 (the Windows App SDK, a dependency; a packaged app) | |
| Live Activities | P | `ztk::ios::activity open\|set\|close` | `widgets` | ActivityKit (Swift only): the Swift library | — | `NSSupportsLiveActivities` | P2 | an ongoing notification with progress (`Notification.ProgressStyle`, API 36, Java) | — | |
| App Intents, Siri, Shortcuts, the action button | G | `ztk::app::intents set LIST`, the event `<<Intent>>` | — | App Intents (Swift only): the generic intents of the Swift library | the same on macOS 13 | | P2 | App Actions: the capabilities of `shortcuts.xml` (Java) | — | |
| The link to the watch | G | `ztk::wear::link send\|set`, the event `<<WearMessage>>` | `wear` | WatchConnectivity `WCSession` (ObjC) | — | a watch app in the bundle | P2 | the Data Layer of Wear OS: `MessageClient`, `DataClient` (Play services, a dependency) | — | |
| A watch app and its complications | G | `ztk bundle --watch`, the descriptions of `ztk::widget` | `wear` | SwiftUI and WidgetKit on watchOS (Swift only): the generic watch app | — | its own identifier and profile | P2 | a Wear OS app: its own APK | — | |
| Spotlight | P | `ztk::app::spotlight set` | — | CoreSpotlight `CSSearchableIndex` (ObjC) | the same (ObjC) | | P3 | `AppSearchManager`, API 31 (Java) | — (Windows Search indexes files) | |

### The desktop

| Service | Form | Command | Capability | macOS | Needs | P | Windows | Linux |
|---|---|---|---|---|---|---|---|---|
| Menu bar extra, tray | G | `ztk::desktop::tray` (has as `ztk::tray`) | — | has | | — | has (`Shell_NotifyIcon`) | |
| Notifications | G | `ztcl::notify` (has) | `notify` | has: `UNUserNotificationCenter` in an app bundle, else `osascript` | | — | has (a toast of WinRT) | |
| The system dialogs | W | the dialogs of Tk (has) | `file` | has | | — | has (`IFileOpenDialog` and the others) | |
| The store of the platform | G | `ztk::store::` | `store` | StoreKit, as on iOS; needs an app of the Mac App Store with the App Sandbox | the App Sandbox entitlement | P2 | `Windows.Services.Store` (WinRT), as in the purchases table; a package of the Microsoft Store | |
| Launch at login | P | `ztcl::macos::login` | `launch` | ServiceManagement `SMAppService mainAppService` (ObjC) | | P3 | the key `Run` under `HKCU\Software\Microsoft\Windows\CurrentVersion` (Win32), or `StartupTask` for a packaged app (WinRT) | |
| Services menu | P | `ztk::macos::services` | — | `NSApplication.servicesProvider` (ObjC) | `NSServices` in `Info.plist` | P3 | — (a verb of the context menu of Explorer) | |

## Games and purchases first

#730 asks for games and purchases first. The plan of the P1 issues:

0. **The move of `ztk::game` to `ztk::games::loop`**, with the CI check of the top level (see [The tree of names](#the-tree-of-names)).
1. **`ztk::games::players`, `::leaderboard`, and `::achievement` on Game Center** (iOS and macOS). `ztk bundle --allow games` writes the Game Center entitlement. The first issue includes the login flow: GameKit gives a view controller to show when the player has to sign in, and ztk shows it over the Tk window.
2. **`ztk::games::controller`**: the controllers of GameController as Tk events, and their map to the input actions of `ztk::games::loop`. It needs no capability and no entitlement, so it can go first if the owner wants a result to try at once.
3. **`ztk::store::` on StoreKit 1** (iOS and macOS): `product get`, `purchase request`, `purchase list`, `purchase restore`. One observer of the payment queue lives as long as the app, from the start, as Apple asks, so a purchase that ended while the app was closed comes to the script at the next start, as an event `<<Purchase>>`.
4. The Android columns of the same commands (Play Games Services, Play Billing), from the Windows session.

## Tests

- **Simulator.** Game Center works on the Simulator with a sandbox account. StoreKit on the Simulator needs a StoreKit configuration file, which Xcode attaches to a scheme; `ztk` runs an app with no Xcode scheme. The way that needs no Xcode is a sandbox account of App Store Connect on a device. So the tests of `ztk::store::` are: the commands, the errors, and the observer with a fake queue in CI, and a check on a device with a sandbox account before each release. See the decisions.
- **No capability.** A test proves that each new command is absent with no capability, as ztcl does for its capabilities.
- **`ztk::has`.** A test of each name on each platform.

## Decisions for the owner

1. **The tree of names.** Decided (2026-12-02): the groups of [The tree of names](#the-tree-of-names), with `app`, `desktop`, and `dev`, and all the moves of the audit table in one beta, with the CI check.
2. **StoreKit 1 or StoreKit 2.** Decided (2026-12-02): StoreKit 1 now, in Objective-C through the runtime, with no Swift and no Xcode. The risk stays: Apple deprecated it in iOS 18, and a later iOS can remove it. StoreKit 2 comes with the Swift layer of stage 2.
3. **The test of purchases.** A sandbox account on a device, by hand before each release, plus the fake queue in CI. Or: a StoreKit configuration file, which needs a way to run an app from an Xcode scheme in CI.
4. **`ztk::has`, not `ztk::have`.** `ztk::has` exists, so the proposal keeps it.
5. **The Swift layer.** Decided (2026-12-02): in scope as stage 2, after the APIs of stage 1. Open for stage 2: a Swift library and generic extensions that ztk builds in its release CI, so users need no Xcode (the proposal), or `swiftc` at the bundle step, which needs Xcode on the host of each user. The watch group is `wear`, because `ztcl::watch` is taken.
6. **The capability names** follow the groups (see [Capabilities](#capabilities)): `games`, `store`, `notify`, `auth`, `share`, `media.camera`, `media.microphone`, `media.speech`, `device.bluetooth`, `device.usb`, `device.serial`, `device.hid`, `device.midi`, `device.nfc`, `cloud`, `app`, `wear`. Each is one bit of `Capability` in ztcl (`src/caps.zig`), so each needs a ztcl PR too.
