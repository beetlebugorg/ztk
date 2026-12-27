<!-- area: Platforms -->
- **`--direct` gives the console back after each stop signal** (ztk#2509): with `ZTK_FRAME_STATS`, the third SIGTERM or SIGINT ended the program and left the console in graphics mode. A second signal in the moment of the change back could do the same.
