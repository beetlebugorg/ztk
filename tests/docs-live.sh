#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the live snippets of the docs pages (docs/site/live.js) in a
# headless browser. It builds the site with the web build and opens each
# page that has a live snippet, in light and dark. Each snippet must run.
# The first frame of a snippet with a plain shot (`shot: update`) must
# equal the shot: at most 2 levels in each channel, in all but 0.5 % of
# the pixels. The first snippet of each page then gets edits: a variable
# that the reader changed keeps its value when the code keeps its first
# value, a new first value in the code wins, and an error keeps the last
# good window. X-ray then draws boxes, and Inspect sets -cursor on the
# first widget and writes it into the code. The classic theme and the
# theme Pixel run last. A drag of the grip of each
# window with data-resize must change the canvas, the toplevel, and the
# layout, and give a container .cards that wraps more lines.
# Use: tests/docs-live.sh [page folder ...]     (after: zig build wasm)
# The default is each page with a live snippet, for example widgets/menus.
# Exit status: 0 pass, 1 fail, 77 when a tool or the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
browser=""
for b in chromium chromium-browser google-chrome; do
    command -v "$b" >/dev/null 2>&1 && { browser="$b"; break; }
done
[ -n "$browser" ] || { echo "SKIP: no headless browser (chromium) on the path"; exit 77; }
[ -f "$root/zig-out/web/ztk.wasm" ] || { echo "SKIP: build the web files first: zig build wasm"; exit 77; }
command -v node >/dev/null 2>&1 || { echo "SKIP: node is not on the path (tests/browser.mjs needs it)"; exit 77; }
py="${PYTHON:-python3}"
"$py" -c 'import PIL' 2>/dev/null || { echo "SKIP: python needs PIL (PYTHON=...)"; exit 77; }
work="$(mktemp -d)"
ztk="${ZTK:-$root/zig-out/bin/ztk}"
"$ztk" --headless --allow interp,exec,file,channels,event,package,clock "$root/tools/site.tcl" "$work/site" >/dev/null || { echo "FAIL: the site build"; exit 1; }
port=$("$py" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
[ -x "$root/zig-out/bin/ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
"$root/zig-out/bin/ztk" --headless --allow socket,event "$root/tools/serve.tcl" "$port" "$work/site" >/dev/null 2>&1 &
server=$!
trap 'kill $server 2>/dev/null; rm -rf "$work"' EXIT
sleep 1
pages="$*"
[ -n "$pages" ] || pages="$(cd "$work/site" && grep -lE 'class="live-demo( resizable)?"' -r --include=index.html . | sed 's|^\./||; s|/*index.html$||; s|^$|.|' | sort)"
fail=0
for page in $pages; do
    for scheme in light dark; do
        flag=""
        [ "$scheme" = dark ] && flag="--force-dark-mode --blink-settings=preferredColorScheme=0"
        # $flag has two flags or none.
        # shellcheck disable=SC2086
        ZTK_BROWSER_VIEWPORT=1400x3000x1 ZTK_BROWSER_TIMEOUT_MS=110000 timeout 120 node "$root/tests/browser.mjs" "$browser" "$work/profile-$scheme" \
            "http://127.0.0.1:$port/$page/?snippettest&livescale=2" --use-angle=swiftshader --enable-unsafe-swiftshader $flag \
            > "$work/r.json"
        "$py" - "$work/r.json" "$work/site/assets/shots" "$scheme" "$page" "$work/site/$page/index.html" <<'PY' || fail=1
import json, sys, base64, io, re
from PIL import Image
r = json.load(open(sys.argv[1]))
shots, scheme, page = sys.argv[2], sys.argv[3], sys.argv[4]
still = set(re.findall(r'data-name="([^"]+)" data-still="1"', open(sys.argv[5]).read()))
tag = f"({page}, {scheme})"
fail = 0
live = r.get("live", [])
if not live:
    print(f"FAIL {tag}: the page gave no result"); sys.exit(1)
for item in live:
    name, state = item.rsplit(":", 1)
    if state != "1":
        print(f"FAIL {tag}: the snippet {name} did not run ({state})"); fail = 1; continue
    if name not in still:
        print(f"ok {tag}: {name} runs"); continue
    web = Image.open(io.BytesIO(base64.b64decode(r["png"][name].split(",", 1)[1]))).convert("RGB")
    ref = Image.open(f"{shots}/widget-{name}-{scheme}.png").convert("RGB")
    if web.size != ref.size:
        print(f"FAIL {tag}: {name}: the size {web.size} is not the shot size {ref.size}"); fail = 1; continue
    a, b = web.load(), ref.load()
    bad = worst = 0
    for y in range(web.size[1]):
        for x in range(web.size[0]):
            d = max(abs(p - q) for p, q in zip(a[x, y], b[x, y]))
            worst = max(worst, d)
            bad += d > 2
    share = bad / (web.size[0] * web.size[1])
    ok = share <= 0.005
    fail |= not ok
    print(("ok" if ok else "FAIL") + f" {tag}: {name} runs and equals its shot: {share*100:.3f} % of the pixels differ by more than 2 levels, worst {worst}")
c = r.get("checks", {})
for key, want in (("kept", "2"), ("added", "5"), ("changed", "3"), ("error", "invalid command name \"no_such_command\""), ("stayed", "5"), ("boxes", "yes"), ("cursor", "hand2"), ("written", "yes"), ("classic", "classic"), ("pixel", "pixel")):
    got = c.get(key)
    ok = got == want
    fail |= not ok
    print(("ok" if ok else "FAIL") + f" {tag}: edit check {key} = {got!r}")
# A drag of the grip of a window with data-resize changes the canvas, the
# toplevel, and the layout. A window with .cards that wraps gets more lines.
for key, got in c.items():
    if not key.startswith("resize:"):
        continue
    css, tk, rows, moved = got.split()
    pairs = [x.split("->") for x in (css, tk, rows)]
    ok = pairs[0][0] != pairs[0][1] and pairs[1][0] != pairs[1][1] and moved == "moved"
    if pairs[2][0] != "0":
        ok = ok and int(pairs[2][1]) > int(pairs[2][0])
    fail |= not ok
    print(("ok" if ok else "FAIL") + f" {tag}: {key}: canvas, toplevel, rows: {got}")
sys.exit(fail)
PY
    done
done
exit $fail
