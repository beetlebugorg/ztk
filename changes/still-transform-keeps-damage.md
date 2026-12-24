<!-- area: Speed -->
- **A widget with a CSS `transform` that stands still no longer slows
  each frame**: the CPU renderer drew each pixel of the window in each
  frame while one widget had a transform, as a turned arrow in a button.
  Now a frame whose transforms and their widgets are those of the last
  frame draws only what changed, as a window with no transform does. A
  frame that changes the transformed widget itself draws in whole, as
  before.
