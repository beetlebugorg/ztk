<!-- area: Platforms -->
- **Windows `tk sysnotify` and text selection**: `tk sysnotify` gives an
  error with no `tk systray` icon, as on Windows a notification comes
  from the tray icon, and the tag `sel` of a text widget has a flat
  relief on Windows, as in Tk (#1851).
