# Limits on iOS

These parts of Tk and ztk do not work on iOS, or work in a smaller form.

## The app

- `--icon` has no iOS form. The app has the default icon of iOS.
- `ztk bundle` writes a development app. An app for TestFlight or the App Store needs a distribution certificate, a distribution profile, and an icon.
- Native APIs of iOS, such as the location, the motion sensors, and notifications, are not available.

## Text and input

- The marked text of an input method (Chinese, Japanese, Korean), a swipe on the keyboard, and the corrections of the keyboard do not work.
- The text system of iOS does not draw the text, so the fonts of the system are not available.

## Touch

- A finger gives no button 2. Button 3 comes only from a long press ([Context menus](menus.md#context-menus)).
- ztk has no zoom of its own for a pinch. A script zooms with the pinch events ([Two fingers](../phones.md#two-fingers)).

The [Android](../android/README.md) section has the same app for Android phones.
