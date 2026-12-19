<!-- area: Themes -->
- `rotate`, `scale`, and `transform` now map the quads of a widget, on Vulkan and in the CPU raster, in place of drawing a picture of it first. Text and edges stay sharp. Direct3D 12, Metal, the web build, and the Pi keep the picture for now.
