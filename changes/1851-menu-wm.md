<!-- area: Platforms -->
- **The `wm` of a menu** (#1851): `wm title` and `wm transient` of a menu changed the main window, so a second torn-off menu on Windows failed with an error of a management loop. Each menu now keeps its own title and master.
