<!-- area: Core -->
- **A very long line of a canvas paints at once with the CPU renderer** (#2534). A path of 10,000,000,000 pixels took 15 seconds to paint, and a longer one did not end. The time now depends only on the part that shows.
