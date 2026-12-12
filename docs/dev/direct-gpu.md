# The GPU on a screen of --direct

`ztk --direct` on KMS draws with Vulkan into two images that the screen
shows in turn (ztk#1338). The images have the size of the mode. On a
rotated screen the vertex shaders turn the scene, as they do for the
swapchain of an Android phone, so a rotated screen needs no copy either.
`--output vulkan` asks for this path and fails when the GPU cannot give the
screen an image. `--output auto` with `--renderer auto` takes it when it
works, else the CPU renderer on KMS, else the framebuffer.

A swapchain on a display plane (`VK_KHR_display`) is not used. The images
on KMS give the same frames with the flips and the clock of KMS, which the
frame clock and the statistics of `--direct` use. A first version on the
branch of ztk#1338 had the plane path, and a later commit of that branch
removed it (2026-12-05). The branch does not say why, and the plane path
was not measured.

## Times on a Raspberry Pi 5

Machine: Raspberry Pi 5 (4 GB), Linux 6.18, Mesa 26.2.8 (V3DV), Raspberry
Pi Touch Display 2 on DSI (720x1280), and a screen of 800x480 on HDMI.
Build: `zig build -Doptimize=ReleaseSafe`. Date: 2026-12-12. Command, with
no display server and the console on the screen:

```sh
ZTK_FRAME_STATS=1 zig-out/bin/ztk --direct --direct-unsafe-test-device --tty none \
    --connector DSI-2 --output OUTPUT --renderer RENDERER --rotate R bench/direct-scroll.tcl
```

`bench/direct-scroll.tcl` is the scene of ztk#1298: 300 rows of two labels
and a button in a canvas window item, scrolled by 6 pixels every 16 ms,
600 times. "Draw" is the `draw:` line: the time of a frame, with the wait
for the flip under way on KMS. "Render" and "write" are the `direct draw:`
line: the renderer, and the copy of the changed rows to the screen.
"Dropped" is `replaced`: frames that a newer frame replaced before they
showed. Times are p50 / p99 in microseconds.

| Screen | Output | Renderer | Rotate | Draw | Render | Write | Dropped |
|---|---|---|---|---|---|---|---|
| DSI | KMS, GPU images | vulkan (auto) | 0 | 7286 / 16527 | 2676 / 6433 | 13 / 25 | 16 |
| DSI | KMS | cpu | 0 | 14758 / 18130 | 2926 / 15316 | 3949 / 5387 | 18 |
| DSI | framebuffer (`/dev/fb1`) | cpu | 0 | 6815 / 16399 | 2592 / 13686 | 3903 / 5143 | 17 |
| DSI | KMS, GPU images | vulkan (auto) | 90 | 5856 / 12275 | 2033 / 4049 | 14 / 22 | 17 |
| DSI | KMS, GPU images | vulkan (auto) | 270 | 5975 / 12563 | 2037 / 4032 | 14 / 24 | 17 |
| DSI | KMS, GPU images | vulkan | 180 | 7749 / 12669 | 2838 / 4817 | 14 / 25 | 16 |
| DSI | KMS, read back (before ztk#1338) | vulkan | 90 | 18716 / 30014 | 5869 / 8043 | 12644 / 14837 | 144 |
| DSI | KMS | cpu | 90 | 16664 / 27260 | 2186 / 10785 | 12771 / 15191 | 29 |
| DSI | framebuffer (`/dev/fb1`) | cpu | 90 | 15078 / 22301 | 2046 / 9507 | 12845 / 16298 | 19 |
| HDMI | KMS, GPU images | vulkan (auto) | 0 | 3011 / 8638 | 1335 / 2155 | 24 / 39 | 16 |
| HDMI | KMS | cpu | 0 | 6448 / 11723 | 1039 / 5347 | 2156 / 2293 | 17 |

The framebuffer has no flip to wait for, so its draw time has no wait. The
time from a touch to the frame on the screen (`input to vblank` of the same
statistics) needs a finger on the panel, and these runs had none: it is not
measured.
