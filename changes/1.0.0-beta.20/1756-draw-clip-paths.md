- **Clip paths and the nonzero rule in a picture.** A picture of the drawing API keeps a tree of clip paths, and a fill or a stroke can name its clip. Such a fill keeps its rule, nonzero or even-odd. The sweep of the fill takes the path and each clip around it in one pass, so the renderers draw the clipped triangles with no change.
<!-- area: Canvas -->
