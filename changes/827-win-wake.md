<!-- area: Platforms -->
- **Thread sends wake the headless loop on Windows**: a `thread::send` to
  the main thread of a headless run ends its wait at once, as on Linux
  and macOS, where it waited for a poll of 10 ms (#827).
