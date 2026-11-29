# Limits on Android

These parts of Tk and ztk do not work on Android, or work in a smaller form.

## The app

- `--icon` has no Android form. The APK has the default icon of Android.
- `ztk bundle` writes an APK. Google Play accepts only an Android App Bundle (AAB) for a new app, and `ztk bundle` does not write one.
- Android sends no `<<AppTerminate>>`.
- Native APIs of Android, such as the location and the sensors, are not available.

## Text and input

- The soft keyboard types only the keys of [The soft keyboard](widgets.md#the-soft-keyboard). Accented letters, the other signs, and the letters of other scripts do not type.
- The composition of an input method (Chinese, Japanese, Korean), a word from a swipe, and the corrections of the keyboard do not work.

## Touch

- A finger gives no button 2. Button 3 comes only from a long press ([Context menus](menus.md#context-menus)).
- ztk has no zoom of its own for a pinch. A script zooms with the pinch events ([Two fingers](../phones.md#two-fingers)).

The [iOS](../ios/README.md) section has the same app for the iPhone and the iPad.
