<!-- area: Canvas -->
- **Fix `bbox` and `find` of a path with a sharp corner** (#2486): they left
  out the tip of the miter. They also left out a layer of `-strokes` on an
  item with an empty `-outline`.
- **Fix the corners of a chord and a slice:** they have a bevel, as in Tk,
  and no long spike.
