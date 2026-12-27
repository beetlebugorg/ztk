<!-- area: Platforms -->
- **Wayland: the clipboard before the first key** (ztk#2511): a program that sets the clipboard before the first key or click gives its text to the compositor at the first focus. sway ignored that text.
- **Wayland: a slow compositor** (ztk#2511): ztk waits for a compositor that does not answer yet, and says so after 5 s. It stopped with `WaylandTimeout`. A lost connection still ends the program.
