<!-- area: Fixes -->
- **A window with a clear background no longer turns black in a browser.** With `transparent: true`, the page below ztk went black for one or more frames when the memory of the module grew while WebGL drew. With WebGPU such a frame could fail.
