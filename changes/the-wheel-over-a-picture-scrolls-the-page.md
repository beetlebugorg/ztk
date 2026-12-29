<!-- area: Fixes -->
- **The wheel scrolls a page also when the pointer is over a canvas.** A canvas with no `-scrollregion` has nothing to scroll, but it took the wheel and the touchpad from the page around it. So a page with a map or a drawing did not scroll while the pointer was over that part.
