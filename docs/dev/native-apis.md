# Native platform APIs: the design and the survey

This page is step 1 of #730: the survey of the native services of each platform, with the form, the command, the capability, and the priority of each service. The owner reads it before any code. The Mac session wrote the iOS and macOS columns. The Windows session adds Android and Windows, and the Linux column comes after.

The request of the owner: an app on ztk has complete access to the native features of each platform, "integrated into Tk widgets where it makes sense, a generic api where it makes sense, and platform specific apis otherwise."

## Contents

- [The three forms](#the-three-forms)
- [What exists today](#what-exists-today)
- [The rules](#the-rules)
- [How ztk reaches the frameworks of Apple](#how-ztk-reaches-the-frameworks-of-apple)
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

| Service | Command | Capability | iOS | macOS |
|---|---|---|---|---|
| Notifications (local) | `ztcl::notify` | `notify` | none | has (`UNUserNotificationCenter` in an app bundle) |
| Haptics, vibration, battery, network | `ztcl::device` | `device` | has | the network state only |
| Location, heading | `ztcl::location` | `location` | has | has |
| Motion sensors | `ztcl::motion` | `sensors` | has | none (no sensors) |
| Audio, audio session | `ztcl::audio` | `audio` | none: the ztk part of #1141 adds it | none: #1141 |
| Keychain | `ztcl::mac::keychain` | `keychain` | none | has |
| Preferences | `ztcl::mac::defaults` | `defaults` | none | has |
| Open a link | `ztcl::open` | `launch` | has | has |
| Photo picker | `ztk::ios::photos` | none: the picker runs in a process of iOS | has | — |
| Native views of UIKit | `ztk::ios::*` ([native-mobile-ui.md](native-mobile-ui.md)) | none | has | — |
| Tray, Dock badge, Dock menu | `ztk::tray`, `ztk::taskbar`, `ztk::mac::dockmenu` | none | — | has |
| File dialogs | `tk_getOpenFile` and the others | `file` | has | has |
| A test for a feature | `ztk::has NAME`, `ztcl::has NAME` | none | has | has |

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
- **Swift only**: out of reach with `objc_msgSend`. It needs a small Swift file in the app, which `ztk bundle` cannot compile with no Xcode, or it stays out.

The two that matter most:

- **StoreKit.** StoreKit 2 (`Product`, `Transaction`, `AppStore`) is Swift only. StoreKit 1 (`SKProductsRequest`, `SKPaymentQueue`, `SKPaymentTransactionObserver`, the receipt in `appStoreReceiptURL`) is Objective-C, and Apple marked its main classes deprecated in iOS 18 and macOS 15. It still sells products and subscriptions and restores them. So `ztk::purchase` can be built on StoreKit 1 today. The risk is a future iOS that removes it. See the decisions.
- **Widgets of the home screen, Live Activities, and App Intents** (WidgetKit, ActivityKit, App Intents) are Swift only, and a widget runs as an app extension: a second binary in the bundle. They stay out of this design. Home screen quick actions (`UIApplicationShortcutItem`) are Objective-C and stay in.

## The survey

The columns:

- **Form**: widget (W), generic (G), or platform (P).
- **Command**: the proposed name. A name in a `ztcl::` namespace needs no window.
- **Capability**: the proposed name for `--allow`. "—" is none: the service only shows a view, and the user picks what leaves the app.
- **iOS**, **macOS**: the framework and the class, and the reach (ObjC, deprecated, Swift only).
- **Needs**: an entitlement, a key of `Info.plist`, or a setup outside the app.
- **P**: the priority. P1 is the first issues (games and purchases, as #730 asks). P2 is the next. P3 is later or on request.
- **Android**, **Windows**, **Linux**: for the Windows session and the Linux column.

### Games

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Player sign-in | G | `ztk::players login` | `players` | GameKit `GKLocalPlayer.authenticateHandler`, which can give a view controller to show (ObjC) | GameKit, the same, with an `NSViewController` (ObjC) | the entitlement `com.apple.developer.game-center`; the app in App Store Connect | P1 | | | |
| Leaderboards | G | `ztk::players score`, `ztk::players scores` | `players` | `GKLeaderboard` `submitScore:…`, `loadEntriesForPlayerScope:…` (ObjC) | the same (ObjC) | the leaderboards in App Store Connect | P1 | | | |
| Achievements | G | `ztk::players achieve` | `players` | `GKAchievement` `reportAchievements:…` (ObjC) | the same (ObjC) | the achievements in App Store Connect | P1 | | | |
| The Game Center views | G | `ztk::players show leaderboards\|achievements\|dashboard` | `players` | `GKGameCenterViewController` (ObjC); the access point `GKAccessPoint` (ObjC) | the same (ObjC) | | P1 | | | |
| Saved games | G | `ztk::players save`, `ztk::players load` | `players` | `GKSavedGame`, `GKLocalPlayer` `saveGameData:…` (ObjC) | the same (ObjC) | iCloud on for the app | P2 | | | |
| Game controllers | G, and Tk events | `ztk::controller`, and the events `<<ControllerButton>>`, `<<ControllerAxis>>` | — | GameController `GCController`, `GCExtendedGamepad` (ObjC) | the same (ObjC) | | P1 | | | |
| Controller haptics, lights | G | `ztk::controller rumble`, `ztk::controller light` | — | `GCController.haptics` with Core Haptics, `GCDeviceLight` (ObjC) | the same (ObjC) | | P3 | | | |
| Haptics of the device | G | `ztcl::device haptic` (has on iOS) | `device` | has | `NSHapticFeedbackManager` of a Force Touch trackpad (ObjC) | | P3 | | | |

`ztk::game` already names the ensemble of 2D games ([game-apis.md](game-apis.md)): the loop, the sprites, and the input actions. The game services need another name, so the design proposes `ztk::players`: the player, the scores, the achievements, and the saves, on Game Center and on Play Games. The controller is input, so it comes as Tk events and maps to the input actions of `ztk::game`.

### Purchases and the store

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Products | G | `ztk::purchase products IDS -command` | `purchase` | StoreKit 1 `SKProductsRequest` (ObjC, deprecated); StoreKit 2 `Product.products(for:)` (Swift only) | the same | the products in App Store Connect; a paid apps agreement | P1 | | | |
| Buy | G | `ztk::purchase buy ID -command` | `purchase` | `SKPaymentQueue addPayment:` and an observer of the transactions (ObjC, deprecated) | the same | the same | P1 | | | |
| Subscriptions | G | `ztk::purchase buy`, and the state in `ztk::purchase owned` | `purchase` | StoreKit 1, the same classes (ObjC, deprecated) | the same | the subscription groups in App Store Connect | P1 | | | |
| Restore | G | `ztk::purchase restore -command` | `purchase` | `SKPaymentQueue restoreCompletedTransactions` (ObjC, deprecated) | the same | | P1 | | | |
| Receipt | G | `ztk::purchase receipt` | `purchase` | `NSBundle.appStoreReceiptURL` (ObjC, deprecated); the signed transactions of StoreKit 2 (Swift only) | the same | a server to check it, or a check on the device | P2 | | | |
| Review prompt | G | `ztk::store review` | `purchase` | `SKStoreReviewController requestReviewInScene:` (ObjC, deprecated in iOS 18); `AppStore.requestReview` (Swift only) | `SKStoreReviewController requestReview` (ObjC) | | P2 | | | |
| The page of the app in the store | G | `ztk::store show ID` | `purchase` | `SKStoreProductViewController` (ObjC) | — (open the URL with `ztcl::open`) | | P3 | | | |

### Notifications and the background

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Local notifications | G | `ztcl::notify` (has on macOS) | `notify` | `UNUserNotificationCenter` (ObjC): the iOS host of `notify_host` | has | the permission of the user | P2 | | | |
| Push notifications | G | `ztk::push register -command`, the event `<<Push>>` | `push` | `UIApplication registerForRemoteNotifications` and the delegate methods (ObjC) | `NSApplication registerForRemoteNotifications` (ObjC) | the entitlement `aps-environment`; a push server and an APNs key | P2 | | | |
| Badge of the app | G | `ztk::taskbar badge` (has on macOS) | `notify` | `UNUserNotificationCenter setBadgeCount:` (ObjC) | has | the permission of notifications on iOS | P2 | | | |
| Background tasks | G | `ztk::background schedule refresh\|processing -command` | `background` | BackgroundTasks `BGTaskScheduler` (ObjC) | — (an app keeps running; `NSBackgroundActivityScheduler` for a timer) | `BGTaskSchedulerPermittedIdentifiers` and `UIBackgroundModes` in `Info.plist` | P3 | | | |
| Audio in the background | — | `ztcl::audio` with `allow audio` | `audio` | the key `UIBackgroundModes audio` (#1141) | — | | P1 (#1141) | | | |

### Sign-in, secrets, and biometrics

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Sign in with Apple | P | `ztk::ios::signin apple -command` (and `ztk::mac::` on macOS) | `signin` | AuthenticationServices `ASAuthorizationAppleIDProvider`, `ASAuthorizationController` (ObjC) | the same (ObjC) | the entitlement `com.apple.developer.applesignin` | P2 | | | |
| Sign in with a web account (OAuth) | G | `ztk::signin web URL -scheme NAME -command` | `signin` | `ASWebAuthenticationSession` (ObjC) | the same (ObjC) | the URL scheme of the app | P2 | | | |
| Passkeys | G | `ztk::signin passkey` | `signin` | `ASAuthorizationPlatformPublicKeyCredentialProvider` (ObjC) | the same (ObjC) | the entitlement of associated domains; a file on the web server | P3 | | | |
| Keychain | G | `ztcl::mac::keychain` on macOS; a generic `ztcl::keychain` | `keychain` | Security `SecItemAdd` and the others (C) | has | | P2 | | | |
| Biometrics | G | `ztk::biometric check REASON -command` | `biometric` | LocalAuthentication `LAContext evaluatePolicy:…` (ObjC) | the same (ObjC) | `NSFaceIDUsageDescription` in `Info.plist` | P2 | | | |

### Sharing, files, and personal data

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Share sheet | G | `ztk::share -text -url -file -command` | `share` | `UIActivityViewController` (ObjC) | `NSSharingServicePicker` (ObjC) | | P2 | | | |
| Open a file in another app | G | `ztk::share open FILE` | `share` | `UIDocumentInteractionController` (ObjC) | `ztcl::open` (has) | | P3 | | | |
| Document picker | W | `tk_getOpenFile`, `tk_getSaveFile`, `tk_chooseDirectory` | `file` | `UIDocumentPickerViewController` (ObjC); has for open | `NSOpenPanel` (has) | | P2: save and folders on iOS | | | |
| Photo picker | P | `ztk::ios::photos` (has) | — | has | `PHPickerViewController` on macOS 13 (ObjC) | | P3 | | | |
| Camera | G | `ztk::camera photo\|video -command` | `camera` | `UIImagePickerController` with the source camera (ObjC); AVFoundation `AVCaptureSession` for a live view (ObjC) | `AVCaptureSession` (ObjC) | `NSCameraUsageDescription`, and `NSMicrophoneUsageDescription` for video | P2 | | | |
| Contacts picker | G | `ztk::contacts pick -command` | — | ContactsUI `CNContactPickerViewController` (ObjC) | `CNContactPicker` (ObjC) | | P3 | | | |
| Contacts store | G | `ztcl::contacts` | `contacts` | Contacts `CNContactStore` (ObjC) | the same (ObjC) | `NSContactsUsageDescription` | P3 | | | |
| Calendar and reminders | G | `ztcl::calendar` | `calendar` | EventKit `EKEventStore` (ObjC); EventKitUI for the editor (ObjC) | EventKit (ObjC) | `NSCalendarsFullAccessUsageDescription`, `NSRemindersFullAccessUsageDescription` | P3 | | | |

### Sensors, radios, and place

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Location | G | `ztcl::location` (has) | `location` | has | has (mostly from Wi-Fi) | | — | | | |
| Motion | G | `ztcl::motion` (has) | `sensors` | has | — | | — | | | |
| Bluetooth LE | G | `ztcl::bluetooth` | `bluetooth` | CoreBluetooth `CBCentralManager` (ObjC) | the same (ObjC) | `NSBluetoothAlwaysUsageDescription` | P2 | | | |
| NFC | G | `ztk::nfc read -command` | `nfc` | CoreNFC `NFCNDEFReaderSession` (ObjC); no NFC on an iPad | — | the entitlement `com.apple.developer.nfc.readersession.formats`; `NFCReaderUsageDescription` | P3 | | | |
| Maps | W | a map view: an option of a Tk widget or `ztk::ios::map` | — | MapKit `MKMapView` (ObjC) | the same (ObjC) | | P3 | | | |

### Media and speech

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Audio, audio session, interruptions | G | `ztcl::audio` (#1141) | `audio` | `AVAudioSession`, Core Audio (ObjC, C) | Core Audio (C) | | P1 (#1141) | | | |
| Now playing, remote commands | G | `ztcl::audio nowplaying`, the events of the lock screen | `audio` | MediaPlayer `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter` (ObjC) | the same (ObjC) | `UIBackgroundModes audio` | P2 | | | |
| Text to speech | G | `ztcl::speech say TEXT` | `audio` | AVFoundation `AVSpeechSynthesizer` (ObjC) | the same (ObjC) | | P2 | | | |
| Speech to text | G | `ztk::speech listen -command` | `speech` | Speech `SFSpeechRecognizer` (ObjC) | the same (ObjC) | `NSSpeechRecognitionUsageDescription`, `NSMicrophoneUsageDescription` | P3 | | | |
| Video playback | W | a video player view | `audio` | AVKit `AVPlayerViewController` (ObjC) | `AVPlayerView` (ObjC) | | P3 | | | |

### Cloud and app links

| Service | Form | Command | Capability | iOS | macOS | Needs | P | Android | Windows | Linux |
|---|---|---|---|---|---|---|---|---|---|---|
| Cloud key-value store | G | `ztcl::cloud get\|set\|watch` | `cloud` | `NSUbiquitousKeyValueStore` (ObjC) | the same (ObjC) | the iCloud entitlement with key-value storage | P2 | | | |
| Cloud documents | G | a folder for `file` | `cloud`, `file` | `NSFileManager URLForUbiquityContainerIdentifier:` (ObjC) | the same (ObjC) | the iCloud entitlement with a container | P3 | | | |
| Universal links, URL schemes | G | the event `<<OpenURL>>` with the URL | — | the delegate of the scene, `NSUserActivity` (ObjC) | `application:openURLs:` (ObjC) | the entitlement of associated domains, or `CFBundleURLTypes` | P2 | | | |
| Quick actions of the icon | P | `ztk::ios::shortcuts` | — | `UIApplicationShortcutItem` (ObjC) | the Dock menu (has) | | P3 | | | |
| Widgets of the home screen, Live Activities, App Intents | — | out | — | Swift only; an app extension | Swift only | | out | | | |
| Spotlight | P | `ztk::ios::spotlight index` | — | CoreSpotlight `CSSearchableIndex` (ObjC) | the same (ObjC) | | P3 | | | |

### The desktop

| Service | Form | Command | Capability | macOS | Needs | P | Windows | Linux |
|---|---|---|---|---|---|---|---|---|
| Menu bar extra, tray | G | `ztk::tray` (has) | — | has | | — | | |
| Notifications | G | `ztcl::notify` (has) | `notify` | has: `UNUserNotificationCenter` in an app bundle, else `osascript` | | — | | |
| The system dialogs | W | the dialogs of Tk (has) | `file` | has | | — | | |
| The store of the platform | G | `ztk::purchase` | `purchase` | StoreKit, as on iOS; needs an app of the Mac App Store with the App Sandbox | the App Sandbox entitlement | P2 | | |
| Launch at login | P | `ztcl::mac::login` | `launch` | ServiceManagement `SMAppService mainAppService` (ObjC) | | P3 | | |
| Services menu | P | `ztk::mac::services` | — | `NSApplication.servicesProvider` (ObjC) | `NSServices` in `Info.plist` | P3 | | |

## Games and purchases first

#730 asks for games and purchases first. The plan of the P1 issues:

1. **`ztk::players` on Game Center** (iOS and macOS): `login`, `score`, `scores`, `achieve`, `show`. `ztk bundle --allow players` writes the Game Center entitlement. The first issue includes the login flow: GameKit gives a view controller to show when the player has to sign in, and ztk shows it over the Tk window.
2. **`ztk::controller`**: the controllers of GameController as Tk events, and their map to the input actions of `ztk::game`. It needs no capability and no entitlement, so it can go first if the owner wants a result to try at once.
3. **`ztk::purchase` on StoreKit 1** (iOS and macOS): `products`, `buy`, `owned`, `restore`. One observer of the payment queue lives as long as the app, from the start, as Apple asks, so a purchase that ended while the app was closed comes to the script at the next start, as an event `<<Purchase>>`.
4. The Android columns of the same commands (Play Games Services, Play Billing), from the Windows session.

## Tests

- **Simulator.** Game Center works on the Simulator with a sandbox account. StoreKit on the Simulator needs a StoreKit configuration file, which Xcode attaches to a scheme; `ztk` runs an app with no Xcode scheme. The way that needs no Xcode is a sandbox account of App Store Connect on a device. So the tests of `ztk::purchase` are: the commands, the errors, and the observer with a fake queue in CI, and a check on a device with a sandbox account before each release. See the decisions.
- **No capability.** A test proves that each new command is absent with no capability, as ztcl does for its capabilities.
- **`ztk::has`.** A test of each name on each platform.

## Decisions for the owner

1. **The name of the game services.** `ztk::game` is taken by the 2D games ensemble. The proposal is `ztk::players`. Other names: `ztk::gamecenter` (an Apple name), or subcommands of `ztk::game` (one ensemble for two different things).
2. **StoreKit 1 or a Swift file.** StoreKit 2 is Swift only. The proposal is StoreKit 1 now, in Objective-C through the runtime, with no Swift and no Xcode. The risk: Apple deprecated it in iOS 18, and a later iOS can remove it. The other way: a small Swift file for StoreKit 2, which needs `swiftc` from Xcode at the bundle step, a new kind of build input.
3. **The test of purchases.** A sandbox account on a device, by hand before each release, plus the fake queue in CI. Or: a StoreKit configuration file, which needs a way to run an app from an Xcode scheme in CI.
4. **`ztk::has`, not `ztk::have`.** `ztk::has` exists, so the proposal keeps it.
5. **Widgets, Live Activities, and App Intents** stay out, because they are Swift only and run as app extensions. Is that right, or do you want a plan for extensions?
6. **The capability names**: `players`, `purchase`, `push`, `background`, `signin`, `biometric`, `share`, `camera`, `contacts`, `calendar`, `bluetooth`, `nfc`, `speech`, `cloud`. Each is one bit of `Capability` in ztcl (`src/caps.zig`), so each needs a ztcl PR too.
