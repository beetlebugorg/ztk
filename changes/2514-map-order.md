<!-- area: Compatibility -->
- **`<Map>` before the `<Unmap>` that it interrupts** (ztk#2514): when a binding of the content maps its container again and calls `update`, the container gets `<Map>` there and its `<Unmap>` after it, as in Tk. A window whose `<Map>` binding hides it again gets `<Unmap>`, and its content gets no events.
