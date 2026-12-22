<!-- area: Platforms -->
- **`--direct` moves a layer with a CSS `transform` on the GPU** (ztk#2508): the Vulkan renderer maps the layer, as in a window on Wayland. Each frame made a picture of the layer on the CPU before.
- **A widget that loses its `transform` leaves no copy** (ztk#2508): with the Vulkan renderer, the frame after a `transform` kept the pixels of the moved widget.
