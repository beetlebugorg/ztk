<!-- area: Platforms -->
- **Drags to other apps on X11** (ztk#62). `ztk::dnd drag` on X11 drags files and text to other apps through the XDND protocol, as it does on Wayland. It runs until the drag ends, with the timers and the redraws of the app, and gives `copy`, `move`, or `none`. Before, it was a drag inside the app that returned at once with an empty result. `ztk::has drag-out` is 1 on X11.
