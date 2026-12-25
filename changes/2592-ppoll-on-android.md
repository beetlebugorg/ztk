<!-- area: Platforms -->
- **Fix an app that ends on x86_64 Android at its first wait** (#2592).
  The event loop waited with `poll`, which Android refuses there. It
  waits with `ppoll` now, as on arm64.
