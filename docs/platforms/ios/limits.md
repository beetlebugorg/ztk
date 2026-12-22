# Limits on iOS

These parts of Tk and ztk do not work on iOS, or work in a smaller form.

## The app

- `ztk bundle` writes a development app. An app for TestFlight or the App Store needs a distribution certificate and a distribution profile.
- `ztcl::notify` does not show a notification on iOS, and ztk has no command for the camera. The location, the motion sensors, the battery, the network state, and the haptics work ([Location and motion](features.md#location-and-motion)).

## Touch

- A finger gives no button 2. Button 3 comes only from a long press ([Context menus](menus.md#context-menus)).
- ztk has no zoom of its own for a pinch. A script zooms with the pinch events ([Two fingers](../phones.md#two-fingers)).

The [Android](../android/README.md) section has the same app for Android phones.
