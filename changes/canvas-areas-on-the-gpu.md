- **A scroll of a canvas with many filled shapes takes less work for a
  GPU renderer**: Vulkan, Metal, and Direct3D found the edges of each
  shape again for each frame. Now they keep them while the canvas only
  moves. For a nautical chart of 7,800 items in a window of 1000x700 this
  part of a frame takes 39 ms and not 122 ms.
