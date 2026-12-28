<!-- area: Speed -->
- **`update geometry` gives the sizes with no picture**: a layout that needs a
  size, as `winfo reqheight` or the count of a text, called
  `update idletasks`, which draws and shows a whole picture each time.
  `update geometry` runs the same style, layout, and paint, with the scroll
  commands of a redisplay, and leaves the picture to the loop.
  `update idletasks` is as in Tk. On a desk, a report of Lookout shows
  after 21 to 28 ms with it, and after 45 to 56 with `update idletasks`.
