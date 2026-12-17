<!-- area: Platforms -->
- **A test of a burst of keys on the direct backend (ztk#1344).** One read of an evdev keyboard takes a burst of 23 keys, more than its buffer, so the keys share one frame.
