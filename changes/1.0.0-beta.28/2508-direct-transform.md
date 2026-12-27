<!-- area: Platforms -->
- **`--direct` moves a layer with a CSS `transform` on the GPU** (ztk#2508): the Vulkan renderer maps the layer, as in a window on Wayland. Each frame made a picture of the layer on the CPU before.
- **A widget that loses its CSS `transform` leaves no copy on the screen** (ztk#2508): on Wayland, on Android, and in each other window that Vulkan draws, the frame after a `transform` kept the pixels of the moved widget, until something else drew over them.
