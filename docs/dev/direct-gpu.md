# The GPU on a screen of --direct

`ztk --direct` on KMS draws with Vulkan into two images that the screen
shows in turn (ztk#1338). The images have the size of the mode. On a
rotated screen the vertex shaders turn the scene, as they do for the
swapchain of an Android phone, so a rotated screen needs no copy either.
`--output vulkan` asks for this path and fails when the GPU cannot give the
screen an image. `--output auto` with `--renderer auto` uses it when it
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
| DSI | KMS, GPU images | vulkan (auto) | 0 | 7286 / 16,527 | 2676 / 6433 | 13 / 25 | 16 |
| DSI | KMS | cpu | 0 | 14,758 / 18,130 | 2926 / 15,316 | 3949 / 5387 | 18 |
| DSI | framebuffer (`/dev/fb1`) | cpu | 0 | 6815 / 16,399 | 2592 / 13,686 | 3903 / 5143 | 17 |
| DSI | KMS, GPU images | vulkan (auto) | 90 | 5856 / 12,275 | 2033 / 4049 | 14 / 22 | 17 |
| DSI | KMS, GPU images | vulkan (auto) | 270 | 5975 / 12,563 | 2037 / 4032 | 14 / 24 | 17 |
| DSI | KMS, GPU images | vulkan | 180 | 7749 / 12,669 | 2838 / 4817 | 14 / 25 | 16 |
| DSI | KMS, read back (before ztk#1338) | vulkan | 90 | 18,716 / 30,014 | 5869 / 8043 | 12,644 / 14,837 | 144 |
| DSI | KMS | cpu | 90 | 16,664 / 27,260 | 2186 / 10,785 | 12,771 / 15,191 | 29 |
| DSI | framebuffer (`/dev/fb1`) | cpu | 90 | 15,078 / 22,301 | 2046 / 9507 | 12,845 / 16,298 | 19 |
| HDMI | KMS, GPU images | vulkan (auto) | 0 | 3011 / 8638 | 1335 / 2155 | 24 / 39 | 16 |
| HDMI | KMS | cpu | 0 | 6448 / 11,723 | 1039 / 5347 | 2156 / 2293 | 17 |

The framebuffer has no flip to wait for, so its draw time has no wait.

## Touch selection and the perf kit

With no `--input`, the backend opens one touch panel. It prefers a panel on the bus of the connector (I2C for DSI, USB for HDMI and DP), then the panel whose `ABS_X` and `ABS_Y` ranges fit the screen size, and a panel with `BTN_TOUCH` or protocol B slots over a companion absolute pointer. A panel that sends `BTN_LEFT` and no `BTN_TOUCH` is a touch panel. `ztk direct list` prints the ranges of each touch panel, and `--input DEVICE` chooses one.

`ztk direct perf` runs `bench/direct-scroll.tcl` (ztk#1298) and `bench/direct-drag.tcl` (ztk#1340) for a set time each with `ZTK_FRAME_STATS=1`. It prints the board, the kernel, the mode, the selected touch panel and its ranges, and the frame, draw, input-to-draw, and input-to-vblank times. Run it in the repository on the active VT. The optional time argument of each scene gives the duration in milliseconds.

## Time from a touch to the screen

`bench/direct-drag.tcl` pans the same scene with a finger of `ztk::inject`
on the Touch Display 2, with the command above and no `--output` (the auto
output). "Input to draw" is the time from a move to the end of the draw of
its frame. "Input to vblank" is the time from a move to the vertical blank
that shows its frame. The moves come from a timer of the script, so the
time of the touch controller and of the kernel is not in these numbers.
Date: 2026-12-12. Times are p50 / p99 in microseconds.

| Renderer | Rotate | Input to draw | Input to vblank | Draw |
|---|---|---|---|---|
| auto (vulkan) | 0 | 16,350 / 25,250 | 30,145 / 38,952 | 8,002 / 14,456 |
| auto (vulkan) | 90 | 16,996 / 23,220 | 29,061 / 37,836 | 5,694 / 12,301 |
| cpu | 0 | 25,549 / 40,964 | 38,132 / 48,330 | 15,638 / 18,118 |
| cpu | 90 | 38,369 / 58,329 | 42,051 / 62,426 | 16,672 / 28,843 |
