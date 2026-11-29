# iOS as a first-class platform: the plan

The goal: a developer builds, runs, tests, and ships an iOS app with ztk and has each thing that a developer with Swift and Xcode has, for the apps that ztk is for. The app looks native, works with VoiceOver, reaches the services of the phone, and goes to the App Store from one project, with no Xcode project.

This page lists what ztk has on iOS today, what is missing, and the work in order. The design of the native views is in [native-mobile-ui.md](native-mobile-ui.md), and this plan uses its work items by number. The state of the backend is in [ios.md](ios.md).

## What "first-class" means

Each statement below must be true, and a test or a shipped sample app proves it:

1. **Ship.** `ztk bundle` makes an app that App Store Connect accepts: an icon, the usage texts of each permission, a privacy manifest, the entitlements, and a distribution signature.
2. **Look native.** A script builds each common screen of iOS from native views: navigation, lists, tabs, forms, alerts, sheets, menus, search, and pickers. The Liquid Glass design and each change of a later iOS come from the system.
3. **Accessible.** VoiceOver, Voice Control, Dynamic Type, and the other settings of accessibility work in each native view and each Tk widget.
4. **Type well.** Each keyboard and each input method types into each text widget, with autocorrect, dictation, and the edit menu.
5. **Reach the phone.** The services that apps use most have a command: files, photos, the camera, the share sheet, notifications, location, haptics, the keychain, and links.
6. **Fit the iPad.** Windows of any size, more than one window, the pointer, a hardware keyboard with shortcuts, and the split view.
7. **Develop fast.** A new project from one command, a run in the Simulator and on a device from one command, a reload with no reinstall, the debugger, logs, crash reports, and tests in the Simulator.
8. **Stay current.** Each new iOS gets a check of its SDK in the first weeks: the new APIs that apps need, and the deprecations that touch ztk.

## Today

| Part | State |
|---|---|
| Tk on iPhone and iPad: Metal, touch, multiple fingers, the soft keyboard, safe areas, rotation, dark mode, Dynamic Type, the life of the app, `tk appdata` | Works in the Simulator, tested in CI |
| `ztk --ios` in the Simulator; `ztk bundle` to `.app` and `.ipa` with a development signature | Works. The app is signed with a development profile, but it has not run on a device |
| Native views (`ztk::ios`, work item 1): screens, a navigation stack, labels, buttons, switches, text fields, stacks | ztk#491, in review |
| App icon | Missing: `--icon` has no iOS form |
| Permissions and usage texts in `Info.plist`, entitlements, privacy manifest | Missing |
| Distribution signature for TestFlight and the App Store | Missing |
| Accessibility of Tk widgets on a phone | VoiceOver reads the nodes of `src/a11y.zig` and activates buttons and check buttons (`platform/ios/access.zig`). Missing: the edit of a text and the adjustment of a scale with VoiceOver |
| Input methods (marked text), autocorrect, dictation, the edit menu | Missing |
| Text of the system (San Francisco, the fonts of other scripts) | Missing: `coretext.zig` uses `NSFont` of AppKit, and the bundled fonts draw the text |
| Scroll by drag in a Tk view | In work (the Windows session) |
| Services of the phone | Missing |
| iPad windows, pointer, keyboard shortcuts | Partly: the app runs on iPad, and iPadOS can resize its window. Nothing else is tested |

## What iOS 27 changes

From the headers of the iOS 27 SDK of Xcode 27 (the API marked `ios(27.0)`):

- **Deprecated:** `-[UIScreen displayLinkWithTarget:selector:]` in favor of the same method on `UIWindowScene`. ztk uses `+[CADisplayLink displayLinkWithTarget:selector:]`, which stays. `application:supportedInterfaceOrientationsForWindow:` of the app delegate is deprecated. ztk uses the method of the view controller, which stays.
- **New for apps that use less power:** `UIApplication.systemPrefersReducedResourceUsage` and its notification. ztk gives it to scripts as a virtual event and lowers the frame rate of animations (work item 9 below).
- **New in bars and navigation:** `UIBarMinimization` (a navigation bar that gets smaller as the content scrolls), the visibility priority of a bar button, and the subtitle of a navigation item. The native navigation stack gets them as options.
- **New in tabs and sheets:** the placement of the sidebar of a tab bar controller, and the placement of a sheet. The tab screen and the sheet get them as options.
- **New in scenes:** scene accessories, and a confirmation before a scene closes (for unsaved changes). These go with the work on more than one window.
- **New in text:** text tables and per-edge borders in TextKit 2, type select in lists, and changes to Writing Tools. They matter for the text widget of Tk when it moves to the text system of iOS.

The SDK has no change that breaks the code of ztk today.

## What ztk cannot reach without Swift

Some APIs of Apple exist only in Swift: WidgetKit (widgets on the home screen), ActivityKit (Live Activities), App Intents (Shortcuts and Siri), and StoreKit 2. Their headers in the iOS 27 SDK have no Objective-C class. StoreKit 1 is in Objective-C, and the SDK marks it deprecated since iOS 18. A widget is also an app extension with a SwiftUI view, built as its own target.

The user decided (2026-11-29) that ztk reaches them through **a small Swift library in ztk**, built with `swiftc` of Xcode, with a C interface that the Zig code calls. ztk already needs Xcode for the iOS SDK. A widget or a Live Activity also needs an app extension, so `ztk bundle` learns to build and sign an extension target. The plan puts these APIs last, in phase 6.

## The work in order

Each item lands with its docs (the [documentation plan](native-mobile-ui.md#the-documentation-plan)) and its Simulator test. "Design" means a work item of `native-mobile-ui.md`.

### Phase 1: an app that ships

1. **Run on a device.** Install and start the three games and a sample app on an iPhone. This needs the user to connect the phone (the steps are in ztk#469).
2. **App icon.** `ztk bundle --icon FILE.png` for iOS: an asset catalog compiled with `actool` of Xcode, with the icon sizes of iPhone and iPad.
3. **Project settings in `Info.plist`.** The usage text of each permission, URL schemes, document types, the display name, and the orientations, from the project file `ztk.app` of the `ztk init` work.
4. **Privacy manifest.** `PrivacyInfo.xcprivacy` in each app, with the reasons for each API that Apple lists and ztk calls (to check: the file times of `file mtime`, the boot time of the clock). Apple rejects an app that calls such an API with no reason in its manifest.
5. **Entitlements and distribution.** `ztk bundle --distribution` with a distribution certificate and profile, and the entitlements of the profile. The upload to App Store Connect stays a step of the developer (`xcrun altool` or Transporter).
6. **Logs and crashes.** `puts` and errors also go to the unified log (`os_log`), so Console and a device show them. The bundle keeps a dSYM for the crash reports of Apple.

### Phase 2: native UI for real apps

7. **Lists, delegates, and events** (design items 2 and 5): a list with a data source in Tcl, sections, swipe actions, reorder, and an event when the back button pops a screen. A screen scrolls when its column is longer than the screen.
8. **Alerts, sheets, menus** (design item 3): `UIAlertController`, sheets with detents, context menus, and pull-down menus on buttons. The new placement of a sheet of iOS 27 is an option.
9. **Tabs and the iPad** (design items 5 and 7): a tab screen with the sidebar of iPadOS and its placement of iOS 27, the split view, the toolbar and bar buttons with the visibility priority of iOS 27, the minimization of the navigation bar, and search. The virtual event for `systemPrefersReducedResourceUsage`.
10. **Pickers:** date and time, color, and photos (`PHPickerViewController`, which needs no permission).
11. **Tk inside native screens** (design item 10): a Tk canvas or a Tk frame as a view of a screen, for a chart or a custom widget.

### Phase 3: the quality of Tk on iOS

12. **Accessibility of Tk widgets** (design item 14): a tree of `UIAccessibilityElement` objects from `src/a11y.zig`, so VoiceOver reads and acts on each widget.
13. **Text input:** marked text of the input methods of Chinese, Japanese, and Korean (`UITextInput`), autocorrect, dictation, the edit menu (`UIEditMenuInteraction`), and the selection handles.
14. **Text of the system:** a text system on `CTFont` and `UIFont` for iOS, so Tk text uses San Francisco and the fonts of each script.
15. **Scroll by drag** in a listbox, a text widget, a canvas, and a treeview, with the bounce of iOS (in work).

### Phase 4: the services of the phone

Each service is a capability of its own, off by default (rule 3 of ztcl), with its usage text in `Info.plist` from item 3.

16. **Files and sharing:** the document picker and the Files app, the share sheet, open a link, and the clipboard.
17. **Notifications:** local notifications with their permission. Push notifications need an entitlement and a server, so they come after.
18. **Photos and camera:** the photo picker (item 10) and the camera.
19. **Location, motion, haptics.**
20. **Keychain** for passwords and tokens, and Sign in with Apple.
21. **Background tasks** and the refresh of the app.

### Phase 5: the developer

22. **`ztk init --platforms ios`** with a project that runs at once (the `ztk init` work of the Linux session).
23. **Reload with no reinstall** in the Simulator: the app reads the scripts of the project folder of the Mac and restarts its UI at each change.
24. **The debugger in the Simulator:** `ztcl debug` and its MCP tools attach to the app.
25. **A sample app in the App Store style,** built up by the articles of the docs, kept running by a test, and checked on a device.

### Phase 6: the APIs of Swift

26. **The Swift library:** a Swift package in ztk with a C interface, built for each iOS target with `swiftc`, and linked into the iOS runtime only.
27. **StoreKit 2** for in-app purchases, and **App Intents** for Shortcuts and Siri, through that library.
28. **Widgets and Live Activities:** an app extension in SwiftUI that `ztk bundle` builds and signs with the app, and a way for the script to give the extension its data (an App Group).

### Each year

29. **The check of a new iOS:** read the SDK in June, list the new and deprecated APIs that matter, and add the work here.

## How we know it is done

- A sample app goes from `ztk init` to an `.ipa` that passes the validation of App Store Connect, with one command for each step. The upload stays the developer's step.
- The sample app and the outliner run on an iPhone and an iPad with VoiceOver on, and each screen can be used with VoiceOver alone.
- Each native class and each service has its reference entry, its article, its pictures in light and dark, and its Simulator test in CI.

## Decisions

1. **Swift-only APIs:** yes, through a Swift library in ztk (phase 6). The user decided this on 2026-11-29.
2. **CI:** the iOS tests run in the Simulator on the macOS runners of GitHub, and device tests run by hand. The user decided this on 2026-11-29: the runners of GitHub have no device, and a device farm costs money.
3. **The App Store check:** a session may use the distribution certificate of the user to sign an app and validate it with App Store Connect, with no upload. The user decided this on 2026-11-29. The validation needs these parts, which the user makes in the Apple Developer account, because a session makes no certificate and no profile there:
   - an Apple Distribution certificate with its key in the keychain of the Mac,
   - an App Store provisioning profile for the id of the sample app,
   - an app record in App Store Connect with that id,
   - an App Store Connect API key for `xcrun altool --validate-app`, in `~/.appstoreconnect/private_keys/`.
