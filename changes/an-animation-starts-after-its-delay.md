<!-- area: Animation -->
- **An animation with `-delay` no longer stands still at the end of its delay.** In `ztk --headless` on Linux, about one animation in ten with a delay never started: its state said `running`, and no frame came. Two frames that drew nothing could read the same microsecond of the clock, and the second one then asked for no next frame. It asks for it now. (ztk#2588)
