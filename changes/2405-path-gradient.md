<!-- area: Web -->
- **A gradient fill of a canvas path has no light lines (ztk#2405).** In the WebGL 2 and WebGPU renderers, the edge blend of a fill now finds the edges that two pieces of a nonzero fill share, so it blends only the outline of the path.
