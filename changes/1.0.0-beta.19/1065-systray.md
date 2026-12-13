<!-- area: Tk compatibility -->
- **`tk systray`, `tk sysnotify`, and `wm iconbadge` of Tk 9.** With Tcl 9 a script for Tk 9 that calls them runs, such as tkchat 1.600: they check their arguments as Tk 9.1 does, and `wm iconbadge` shows the count on the taskbar button or the Dock icon. The tray icon and the notification do not show yet.
