<!-- area: Compatibility -->
- **`pack propagate` and `grid propagate` with 0 after a layout** (ztk#2504): a container with `-width` or `-height` keeps the size that its content gave it, as in Tk, until a `configure` of the container. It went back to `-width` and `-height` at once.
