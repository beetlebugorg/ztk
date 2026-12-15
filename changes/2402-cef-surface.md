<!-- area: Widgets -->
- **Chromium web view on macOS:** the page draws on the GPU into an IOSurface of its own, and the window shows that surface under the widget. The pixels of a frame no longer go through the CPU, so a scroll of a page costs much less CPU (ztk#2402).
