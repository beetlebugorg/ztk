- **A scroll of a canvas sends no shapes to the GPU**: Vulkan, Metal, and
  Direct3D made the triangles of each filled shape and each line again for
  each frame, and copied all of them. Now they stay in a buffer of the GPU,
  and a frame of a scroll sends only the new place of the canvas.
