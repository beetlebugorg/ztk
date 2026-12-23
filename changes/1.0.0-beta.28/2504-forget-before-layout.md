<!-- area: Compatibility -->
- **The size of a container that loses its content before its first layout** (ztk#2504): a frame or a toplevel with `-width` and `-height` keeps that size after a `pack` and a `pack forget` of its only content with no update between them, as in Tk. It was 1 by 1 pixel, and a toplevel was 200 by 200.
