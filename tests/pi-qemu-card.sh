#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Boots the kernel of the runtime pi-zero2 in QEMU raspi3b with the SD
# card of `ztk bundle --target pi-zero2` (ztk#2446) and checks that the
# app of the card runs: the UART has "tclos: card: read, app from the
# card", the line that the app prints, and "tclos: ztk running", and a
# screen dump of the monitor has the white text of the label of the app
# in its top band. QEMU runs no firmware of the Pi: it loads the kernel
# with -kernel and the card as an SD drive, padded to 128 MiB.
# It exits 77 with no qemu-system-aarch64, no kernel, or no firmware of
# the Pi in the cache (ZTK_PI_FIRMWARE names a folder with it).
# Use: tests/pi-qemu-card.sh [ztk] [kernel]
#   zig build runtimes -Druntime-targets=pi-zero2
set -eu
ztk=${1:-zig-out/bin/ztk}
kernel=${2:-zig-out/lib/ztk/runtime/pi-zero2/ztk.img}
command -v qemu-system-aarch64 > /dev/null || { echo "pi-qemu-card: skip: no qemu-system-aarch64" >&2; exit 77; }
[ -f "$kernel" ] || { echo "pi-qemu-card: skip: no kernel $kernel" >&2; exit 77; }
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
printf 'puts "app from the card: [winfo exists .]"\nlabel .l -text {CARD APP} -fg white -font {Helvetica 40 bold}\npack .l -side top\n' > "$dir/main.tcl"
if ! "$ztk" bundle --target pi-zero2 --runner "$kernel" -o "$dir/card.img" "$dir/main.tcl" 2> "$dir/err" < /dev/null; then
	cat "$dir/err" >&2
	echo "pi-qemu-card: skip: no firmware of the Pi (ZTK_PI_FIRMWARE or the cache)" >&2
	exit 77
fi
truncate -s 128M "$dir/card.img"
python3 -I - "$dir" "$kernel" <<'EOF'
import os, socket, subprocess, sys, time
d, kernel = sys.argv[1], sys.argv[2]
uart, mon, dump = os.path.join(d, 'uart.txt'), os.path.join(d, 'mon.sock'), os.path.join(d, 'screen.ppm')
p = subprocess.Popen(['qemu-system-aarch64', '-M', 'raspi3b', '-kernel', kernel,
    '-drive', 'file=' + os.path.join(d, 'card.img') + ',if=sd,format=raw',
    '-serial', 'file:' + uart, '-display', 'none',
    '-monitor', 'unix:' + mon + ',server,nowait', '-no-reboot'],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    text, t0 = '', time.time()
    while time.time() - t0 < 90 and 'tclos: ztk running' not in text:
        time.sleep(1)
        if os.path.exists(uart):
            text = open(uart, errors='replace').read()
    for line in ('tclos: card: read, app from the card', 'app from the card: 1', 'tclos: ztk running'):
        assert line in text, 'no line "%s" on the UART:\n%s' % (line, text)
    time.sleep(3)
    s = socket.socket(socket.AF_UNIX)
    s.connect(mon)
    time.sleep(0.5)
    s.recv(4096)
    s.sendall(('screendump %s\n' % dump).encode())
    for _ in range(50):
        time.sleep(0.2)
        if os.path.exists(dump) and os.path.getsize(dump) > 0:
            break
    time.sleep(1)
    s.sendall(b'quit\n')
finally:
    try:
        p.wait(10)
    except subprocess.TimeoutExpired:
        p.kill()
data = open(dump, 'rb').read()
# A binary PPM: P6, the width, the height, 255, then RGB.
head = data.split(b'\n', 3)
w, h = map(int, head[1].split())
px = head[3]
assert (w, h) == (800, 480), (w, h)
white = sum(1 for y in range(0, 80) for x in range(0, w)
            if min(px[(y * w + x) * 3:(y * w + x) * 3 + 3]) > 200)
assert white > 200, 'no text of the label in the top band (%d white pixels)' % white
print('pi-qemu-card: ok: the app of the card runs, %d white pixels of its label' % white)
EOF
