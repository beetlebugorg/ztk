<!-- area: Compatibility -->
- **`<Unmap>` and `<Map>` of the content** (ztk#2504): the content of `place` leaves the screen with its container, and the content of a withdrawn or iconic toplevel gets `<Unmap>`, and `<Map>` when the toplevel comes back. A widget gets `<Unmap>` after its content. `winfo ismapped` gives 0 for the content of a container at once after `pack forget`.
