<!-- area: Bundle -->
- **Fix an APK that Android refused to install when a folder argument held the main script** (#2591). `ztk bundle -o App.apk main.tcl .` wrote `assets/app/main.tcl` twice. Now each name is in the APK once, the first one given.
