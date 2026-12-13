<!-- area: Tk compatibility -->
- **The vector example runs on Tcl 9.** `examples/vector.tcl` names its variables with `::vec::`, because Tcl 9 no longer looks up a relative name such as `vec::P` in the global namespace. Its console hides `exit`, so the console cannot end the app.
- **A zoom keeps the size of a window taller than the screen.** `wm attributes . -zoom` changed the size of a window with a `wm geometry` taller than the screen: the old size was cut to the screen before the backend resized the window, so a game that zooms to fit, such as Skate Pond at 800 by 1280, zoomed up to 4.
