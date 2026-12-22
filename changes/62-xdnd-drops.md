<!-- area: Platforms -->
- **Drops from other apps on X11** (ztk#62). A widget of `tkdnd::drop_target` on X11 gets files, text, and links from the file manager and other apps through the XDND protocol, with the same `<<Drop>>` events as on Wayland. The other app can drop only over such a widget. On Wayland and X11, a drop of links on a target of text gives the links, one on each line.
