<!-- area: Text -->
- A smooth scroll of a text by the wheel or a key moves on the render thread: the paint covers the lines of the start and of the end of the move, so the UI thread does not paint each frame of it (#2321).
