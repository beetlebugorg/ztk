<!-- area: Performance -->
- **A canvas line or polygon of many points draws about ten times faster** with the CPU renderer: each tile of 64 pixels reads only the triangles at its columns. A line of 7700 points takes 66 ms a frame in place of 630 ms (ztk#2470).
