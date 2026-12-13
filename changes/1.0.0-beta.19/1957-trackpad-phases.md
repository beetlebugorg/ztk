<!-- area: Platforms -->
- **The phases of a trackpad gesture on macOS (#1957):** ztk reads the `phase` and the `momentumPhase` of AppKit. A list pulled past its end keeps the band while the fingers rest on the trackpad and springs back after they lift, as an `NSScrollView` does. A new gesture picks its own axis at once, so a sideways swipe right after a vertical one goes across.
