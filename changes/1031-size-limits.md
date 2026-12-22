<!-- area: Platforms -->
- **Wayland: the size limits of a window** (#1031): the compositor gets the sizes of `wm maxsize` and `wm resizable`, and the limits have the height of the title bar that ztk draws. A window that takes its size from its content can use the full height of `wm maxsize` below that bar.
