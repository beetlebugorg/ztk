<!-- area: Web -->
- **The WebGPU renderer draws only what changed** (ztk#689): it keeps the frame in a texture, draws in the boxes of the damage of the scene, and copies the texture to the canvas. A frame with no change draws nothing. One item that moves on a canvas of 1,365 items drew 50 frames in a second in place of 7 (headless Chromium with WebGPU in software on 4 CPUs, 2026-12-21).
