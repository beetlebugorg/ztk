#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the observe mock-up (examples/observe-mock) in ztk --headless:
# a frozen start in each view and state with no error, the four flows of
# tests/observe-mock.tcl with ztk::inject, and the frame time of the live
# view at 1100x700 with ZTK_FRAME_STATS (the draw is the CPU renderer of
# the headless backend). The frame time is printed, and a p99 of the
# frame or the draw over 16 ms is a failure only with STRICT=1, because a
# Debug build is slower.
# With the argument `shots`, it writes each view and state in light and
# dark at scale 2 into examples/observe-mock/shots, as
# observe-SCREEN-STATE-SCHEME.png, and a contact sheet of each scheme
# into zig-out/observe-mock. The sheets need a Python with Pillow
# (PYTHON, default python3).
# Use: tests/observe-mock.sh [shots]      (after: zig build)
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${ZTK:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
dir="$root/examples/observe-mock"
cap=""
command -v systemd-run >/dev/null 2>&1 && cap="systemd-run --user --scope -q -p MemoryMax=4G -p MemorySwapMax=0 --"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail=0
check() {
    if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi
}
# quiet LOG: the log has no line other than the frame count and slow frames.
quiet() { ! grep -v -e '^frames: ' -e '^ztk: slow frame ' "$1" | grep -q .; }

# Each view and state starts with no error.
for args in "-view overview" "-view events" "-view network" "-view memory" "-view frames" \
    "-route thread=thread2,proc=::net::poll" "-view network -route conn=sock5" \
    "-state empty" "-state disconnected" "-back 30" "-size 800x600 -route thread=thread2" "-size 1440x900"; do
    (cd "$dir" && ZTK_NO_ANIMATION=1 timeout 60 $cap "$ztk" --headless --exit-after-frames 3 main.tcl -freeze 20 $args >"$work/out" 2>&1)
    check "start: $args" 'quiet "$work/out"'
done

# The flows.
(cd "$dir" && timeout 120 $cap "$ztk" --headless main.tcl -freeze 20 -test "$root/tests/observe-mock.tcl" >"$work/flows" 2>&1)
rc=$?
grep -e '^ok' -e '^FAIL' "$work/flows"
quiet_flows() { ! grep -v -e '^ok: ' -e '^frames: ' -e '^ztk: slow frame ' "$work/flows" | grep -q .; }
check "flows: each check passes" '[ $rc -eq 0 ] && ! grep -q "^FAIL" "$work/flows" && quiet_flows'

# The frame time of the live view: 8 s of updates at 5 samples a second.
(cd "$dir" && ZTK_FRAME_STATS=1 timeout 120 $cap "$ztk" --headless main.tcl -size 1100x700 -exit-after 8000 >/dev/null 2>"$work/stats")
grep -E '^(events|style|layout|paint|render|frame|draw):' "$work/stats"
frame99=$(sed -nE 's/^frame: p50 [0-9]+ us, p99 ([0-9]+) us.*/\1/p' "$work/stats")
draw99=$(sed -nE 's/^draw: count [0-9]+, replaced [0-9]+, p50 [0-9]+ us, p99 ([0-9]+) us.*/\1/p' "$work/stats")
check "frame time: the stats print" '[ -n "$frame99" ] && [ -n "$draw99" ]'
if [ "${STRICT:-0}" = 1 ]; then
    check "frame time: p99 of the frame and the draw under 16 ms" '[ "${frame99:-99999}" -lt 16000 ] && [ "${draw99:-99999}" -lt 16000 ]'
fi

# The pictures.
if [ "${1:-}" = shots ]; then
    shots="$dir/shots"
    sheets="$root/zig-out/observe-mock"
    mkdir -p "$shots" "$sheets"
    while read -r name args; do
        [ -n "$name" ] || continue
        for scheme in light dark; do
            flag=""
            [ "$scheme" = dark ] && flag="--dark"
            file="$shots/observe-$name-$scheme.png"
            (cd "$dir" && ZTK_NO_ANIMATION=1 timeout 120 $cap "$ztk" --headless $flag --scale 2 --exit-after-frames 3 \
                --screenshot "$file" main.tcl -freeze 20 $args >"$work/out" 2>&1)
            if [ -s "$file" ] && quiet "$work/out"; then echo "wrote $file"; else echo "FAIL: no picture $file"; cat "$work/out"; fail=1; fi
        done
    done <<'EOF'
overview-live -view overview
thread-live -route thread=thread2
proc-drill -route thread=thread2,proc=::net::poll
events-live -view events
network-live -view network
traffic-live -view network -route conn=sock5
memory-live -view memory
frames-live -view frames
overview-palette -palette net_po
overview-paused -back 30
overview-empty -state empty
network-disconnected -view network -state disconnected
EOF
    for scheme in light dark; do
        "${PYTHON:-python3}" -I - "$shots" "$scheme" "$sheets/observe-sheet-$scheme.png" <<'PY' || fail=1
import pathlib, sys
from PIL import Image, ImageDraw
shots, scheme, out = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
order = "overview-live thread-live proc-drill traffic-live network-live events-live memory-live frames-live overview-palette overview-paused overview-empty network-disconnected".split()
files = [shots / f"observe-{n}-{scheme}.png" for n in order if (shots / f"observe-{n}-{scheme}.png").exists()]
w, h, pad, cols = 660, 420, 24, 3
rows = (len(files) + cols - 1) // cols
bg = (248, 244, 234) if scheme == "light" else (26, 25, 21)
fg = (42, 39, 33) if scheme == "light" else (228, 221, 205)
sheet = Image.new("RGB", (cols * (w + pad) + pad, rows * (h + pad + 22) + pad), bg)
d = ImageDraw.Draw(sheet)
for i, f in enumerate(files):
    im = Image.open(f).convert("RGB")
    im.thumbnail((w, h), Image.LANCZOS)
    x, y = pad + (i % cols) * (w + pad), pad + (i // cols) * (h + pad + 22)
    sheet.paste(im, (x, y + 22))
    d.text((x, y + 4), f.name[len("observe-"):-len(f"-{scheme}.png")], fill=fg)
sheet.save(out)
print("wrote", out)
PY
    done
fi
exit $fail
