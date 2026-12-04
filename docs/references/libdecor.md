# libdecor

The title bar that ztk draws on Wayland (`src/titlebar.zig`, `src/platform/wl/decor.zig`, and the decorations part of `src/platform/wayland.zig`) follows the design of libdecor. ztk links no part of libdecor and has none of its code. It takes the steps, the states, and some constants.

| Source | License | Use |
|---|---|---|
| libdecor 0.2.5 (gitlab.freedesktop.org/libdecor/libdecor, commit `59c498af`): `src/libdecor.c` | MIT | The window geometry with the frame (`frame_set_window_geometry`), the size limits with the frame and the limits of a window that is not resizable (`libdecor_frame_apply_limits`), the states of the toplevel with each tiled edge and `suspended`, `configure_bounds`, and `wm_capabilities` |
| `src/plugins/cairo/libdecor-cairo.c` of the same release | MIT | The frame of each state (`window_state_to_decoration_type`: no frame in full screen, no shadow when maximized, a shadow with no paint when tiled), the shadow margin of 24 pixels as the resize area, and the corner zones of two margins (`component_edge`) |
| `src/plugins/gtk/libdecor-gtk.c` of the same release | MIT | The gestures of the title bar: a move after the drag threshold, a double click, and the window menu at a right click (`handle_titlebar_gesture`); the button layout of the desktop |
| `src/desktop-settings.c` of the same release | MIT | The keys that a client reads through `org.freedesktop.portal.Settings` |

The look of the bar in `src/themes/modern-linux.css` is not from libdecor. Its colors and the window radius of 12 pixels are the values of the header bar of libadwaita 1.6.0 (`doc/css-variables.md`: `--headerbar-bg-color`, `--headerbar-fg-color`, `--headerbar-backdrop-color`, `--headerbar-shade-color`, and `--window-radius`). ztk has no code of libadwaita.

ztk does not use `src/plugins/common/libdecor-cairo-blur.c` (from weston). `src/paint.zig` draws the shadow.

ztk draws the frame into the one surface of the window, not into subsurfaces as libdecor does. ztk owns the buffer of the window, so the renderer draws the frame with the content, at the fractional scale. The dma-buf of the Vulkan path has no alpha, so a window that Vulkan draws has no shadow and no margin.
