<!-- area: Canvas -->
- **`tools/speed-guard.tcl` times a canvas of 10 000 items (#1240):** a paint, a paint after 1 000 changes, a search of an area, and a move each have a floor in `tools/speed-floor.txt`, so a change that slows one of them fails the check.
