<!-- area: Platforms -->
- **`ZTK_RENDER_DEBUG=1` lists the XBGR8888 dma-buf modifiers that the Vulkan device can make.** `tests/wayland-dmabuf-reject.sh` reads the list and skips on a device that can make fewer than two of the modifiers that it tests, linear aside.
