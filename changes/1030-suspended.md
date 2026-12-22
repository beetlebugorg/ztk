<!-- area: Platforms -->
- **A second window draws again after the compositor hid it** (ztk#1030): on a Wayland compositor with `xdg_wm_base` version 6, such as GNOME, a toplevel other than `.` kept its old picture after it was minimized or covered, and a window that started in that state never showed. The main window had only the second fault.
