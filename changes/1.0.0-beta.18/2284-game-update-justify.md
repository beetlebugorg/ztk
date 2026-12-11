<!-- area: Games -->
- **`update` returns while a `ztk::game` loop runs on the headless backend with the real clock.** The loop asked for the next frame at each frame, and the headless backend gives a frame at once, so `update` drew frames with no end. The loop now asks for a frame at most each 4 ms. The examples of the reference run with `--clock virtual`, as before the real clock became the default of `--headless`.
- **The reference has the option `-justify` of `ttk::button`, of Tcl 9.1 mode.**
