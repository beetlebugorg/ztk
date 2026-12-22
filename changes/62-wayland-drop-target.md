<!-- area: Platforms -->
- **Drops on Wayland go to the widget under the pointer** (ztk#62). A drop of another app went to the widget in the top left corner of the window. The other app now also sees that a drop is possible only over a widget of `tkdnd::drop_target` that accepts the data, not over the whole window.
