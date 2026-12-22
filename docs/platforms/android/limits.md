# Limits on Android

These parts of Tk and ztk do not work on Android, or work in a smaller form.

## The app

- `ztk bundle` writes an APK. Google Play accepts only an Android App Bundle (AAB) for a new app, and `ztk bundle` does not write one.
- Android sends no `<<AppTerminate>>`.
- `ztcl::notify` does not show a notification on Android, and ztk has no command for the camera. The location, the motion sensors, the battery, the network state, and the haptics work ([The manifest and permissions](features.md#the-manifest-and-permissions)).

## Text and input

- An APK with no `classes.dex` gets only the key events of the soft keyboard: the Latin letters, the digits, the space, the comma, the period, Backspace, and Enter. `ztk bundle` writes the `classes.dex`.
- The text is in the fonts of ztk, Inter and JetBrains Mono, and ztk does not use the fonts of Android. A character that these fonts do not have, such as a Chinese character or an emoji, shows as the missing glyph.

## Touch

- A finger gives no button 2. Button 3 comes only from a long press ([Context menus](menus.md#context-menus)).
- ztk has no zoom of its own for a pinch. A script zooms with the pinch events ([Two fingers](../phones.md#two-fingers)).

The [iOS](../ios/README.md) section has the same app for the iPhone and the iPad.
