<!-- area: Platforms -->
- **A maximized window on Wayland no longer ends the program.** A change of the size of a maximized or full screen window, by `wm geometry`, `wm minsize`, or new content, gave Weston a frame of another size than it asked for, and Weston then ended the program. The size is now for the window after that state (#2564).
- **One tap opens a cascade and picks nothing in it.** With no room at a side, a cascade of a drawn menu opens over its parent, and the release of the same tap ran its first entry.
