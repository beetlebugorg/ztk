#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the live demos of the docs site in a headless browser. It builds
# the site with the web build, opens the landing page, and makes each
# card go live. Each card must run its script, and its first frame must
# equal its poster (the picture in assets/shots of the built site, scale 2): at most 2
# levels in each channel, in all but 0.5 % of the pixels. The poster of
# the card desk-spreadsheet (the row "On the desktop") is the shot
# spreadsheet. The demo card gets a click on Count and typed text, the
# gallery card gets a click on a checkbutton, and the spreadsheet of the
# row gets the value 500 in B2 and the formula =B2*2 in B8.
# The size check then opens the playground with each example and the
# landing page at the window sizes 1440x900, 1280x800, and 390x844 and
# at devicePixelRatio 1, 2, and 3, in light and dark. Each canvas must
# show its window at the size of its poster (in CSS pixels, half the
# poster in pixels) or, for a card, with the aspect ratio of the poster,
# and its backing store must be the CSS size times devicePixelRatio. At
# ratio 2 the image of the playground must equal the poster.
# Last, tests/touch.mjs plays the games on two phone sizes with touch
# events, in portrait, in landscape, and on the whole screen, and checks
# the picker of the Toys page and the playground on the same phones.
# The site build also must show no comment of the Markdown as text, and
# the forced dark theme must give a dark page on a light system. Each page
# must use the font Inter with no failed request to the site, and the
# preview of the playground must show the whole window of each example
# (tests/pages.mjs). The Output panel of the playground must show the
# lines of puts (tests/playground-output.mjs).
# Each test runs, and a failed test does not stop the tests after it:
# the script prints the FAIL lines of each test and, at the end, the
# names of the failed tests. Only a failed site build stops it, because
# the other tests need the site.
# Use: tests/site.sh      (after: zig build wasm)
# A failed poster prints the box of the pixels that differ, and with
# ZTK_SITE_KEEP=DIR the script keeps the live picture and a map of those
# pixels in DIR.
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
# The names of the failed tests, for the line at the end.
fail=0
failed=""
failed_test() {
    fail=1
    failed="$failed $1"
}
ztk="${ZTK:-$root/zig-out/bin/ztk}"
"$ztk" --headless --allow interp,exec,file,channels,event,package,clock "$root/tools/site.tcl" "$work/site" >/dev/null || { echo "FAIL: the site build"; exit 1; }
# No page shows a comment of the Markdown as text (`&lt;!--`), as the note
# of tools/wasm-tk-gen.py at the top of docs/other-languages/phone-api.md once did.
hits="$(grep -rl --include=index.html '&lt;!--' "$work/site" || true)"
[ -z "$hits" ] || { echo "FAIL: a comment of the Markdown shows as text on these pages:"; echo "$hits" | sed "s|^$work/site/||"; failed_test comments; }
# The command reference: its index page, the links to it in the top bar
# and in the menu, and its pages in sitemap.xml and llms.txt (ztk#820).
"$py" -I "$root/tests/site-reference.py" "$work/site" || failed_test reference
port=$("$py" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
[ -x "$root/zig-out/bin/ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
"$root/zig-out/bin/ztk" --headless --allow socket,event "$root/tools/serve.tcl" "$port" "$work/site" >/dev/null 2>&1 &
server=$!
trap 'kill $server 2>/dev/null; rm -rf "$work"' EXIT
sleep 1
# The left rail on the pages of the reference: its group stays open, the
# current command is marked and in view, and the open groups stay open
# from page to page (ztk#815).
timeout 120 node "$root/tests/site-rail.mjs" "$browser" "$work/profile-rail" "http://127.0.0.1:$port/" || failed_test rail
# The observe panel as a live app of a bundle (#923) on a page of its
# own that it fills (#965): at a desktop width it starts, its window has
# the size of the stage, a click on a view changes the main pane, the
# pause button stops the values, and the page has no layout shift; at a
# phone width the page keeps the still picture. The line gives the size
# of the download and the time to the first frame. The page observe/live/
# has the picture and loads no app.
if grep -Eq 'assets/(showcase|live|app)\.js|\.wasm' "$work/site/observe/live/index.html"; then
    echo "FAIL: observe/live/ loads an app"
    failed_test observe-live
else
    echo "ok: observe/live/ loads no app"
fi
# The games on a phone, with the touch events of the DevTools protocol,
# in portrait, in landscape, and on the whole screen. It is the longest
# test, so it runs in its own browser beside the tests below, and its
# lines come at its place in the order.
timeout 2400 node "$root/tests/touch.mjs" "$browser" "$work/profile-touch" "http://127.0.0.1:$port/" \
    --use-angle=swiftshader --enable-unsafe-swiftshader > "$work/touch.log" 2>&1 &
touch=$!
# The pages of tests/browser.mjs: the observe panel, the posters, and the
# size check. They run in one browser for each set of flags, each case
# in a new browser context, and $jobs cases at the same time
# (tests/browser-pool.mjs, ztk#1087). SITE_JOBS sets the count; the
# default is the count of CPUs. The checks below read the file of each
# case in a fixed order, so the log has the same order in each run.
cp "$root/tests/aspect.html" "$work/site/aspect.html"
jobs="${SITE_JOBS:-$(nproc 2>/dev/null || echo 2)}"
sw='"--use-angle=swiftshader","--enable-unsafe-swiftshader"'
dark='"--force-dark-mode","--blink-settings=preferredColorScheme=0"'
case_line() { # out url viewport window timeout flags
    printf '{"out":"%s","url":"%s","viewport":"%s","window":"%s","timeoutMs":%s,"flags":[%s]}\n' "$@"
}
{
    for scheme in light dark; do
        f="$sw"
        [ "$scheme" = dark ] && f="$sw,$dark"
        case_line "$work/$scheme.json" "http://127.0.0.1:$port/index.html?livetest&livescale=2" 1400x3000x1 "" 170000 "$f"
        for win in 1440,900 1280,800 390,844; do
            for dpr in 1 2 3; do
                case_line "$work/size-$scheme-$win-$dpr.json" "http://127.0.0.1:$port/aspect.html" "$(echo "$win" | tr , x)x$dpr" "$win" 290000 "$f"
            done
        done
    done
    for vp in 1920x1080x1 1100x700x1 390x844x3; do
        case_line "$work/observe-$vp.json" "http://127.0.0.1:$port/observe/app/?apptest" "$vp" "" 110000 "$sw"
    done
} > "$work/cases.jsonl"
timeout 1200 node "$root/tests/browser-pool.mjs" "$browser" "$work/pool" "$jobs" "$work/cases.jsonl" || failed_test browser-pool
for vp in 1920x1080x1 1100x700x1 390x844x3; do
    "$py" -I - "$work/observe-$vp.json" "$vp" "$work/site/apps/observe/observe.wasm" <<'PY' || failed_test "observe-$vp"
import gzip, json, sys
r = json.loads(open(sys.argv[1]).read() or "{}")
vp, wasm = sys.argv[2], sys.argv[3]
phone = vp.startswith("390")
bad = []
if not r:
    bad.append("no result")
elif phone:
    if not r.get("narrow") or not r.get("still"):
        bad.append(f"the phone width shows no still picture: {r}")
else:
    if r.get("error"):
        bad.append(f"the app did not start: {r['error']}")
    for k in ("fill", "live", "view", "pause"):
        if not r.get("checks", {}).get(k):
            bad.append(f"check {k} failed")
if r and r.get("shift", 0) > 0.01:
    bad.append(f"layout shift {r['shift']:.3f}")
data = open(wasm, "rb").read()
size = f"{len(data):,} bytes, {len(gzip.compress(data, 9)):,} with gzip"
if bad:
    print(f"FAIL: observe/app/ {vp}: " + "; ".join(bad))
    sys.exit(1)
first = f", first frame at {r['first_ms']} ms" if "first_ms" in r else ""
what = "the still picture" if phone else f"the app runs in a window of {r['window'][0]}x{r['window'][1]}, a view and the pause work"
print(f"ok: observe/app/ {vp}: {what}, no layout shift; observe.wasm {size}{first}")
PY
done
for scheme in light dark; do
    "$py" - "$work/$scheme.json" "$work/site/assets/shots" "$scheme" <<'PY' || failed_test "posters-$scheme"
import json, os, sys, base64, io
from PIL import Image, ImageChops
r = json.load(open(sys.argv[1]))
shots, scheme = sys.argv[2], sys.argv[3]
fail = 0
live = r.get("live", [])
if not live:
    print(f"FAIL ({scheme}): the page gave no result"); sys.exit(1)
for item in live:
    name, state = item.split(":")
    if state != "1":
        print(f"FAIL ({scheme}): the card {name} did not go live ({state})"); fail = 1; continue
    web = Image.open(io.BytesIO(base64.b64decode(r["png"][name].split(",", 1)[1]))).convert("RGB")
    ref = Image.open(f"{shots}/{name.removeprefix('desk-')}-{scheme}.png").convert("RGB")
    if web.size != ref.size:
        print(f"FAIL ({scheme}): {name}: the size {web.size} is not the poster size {ref.size}"); fail = 1; continue
    a, b = web.load(), ref.load()
    bad = worst = 0
    box = [web.size[0], web.size[1], -1, -1]
    for y in range(web.size[1]):
        for x in range(web.size[0]):
            d = max(abs(p - q) for p, q in zip(a[x, y], b[x, y]))
            worst = max(worst, d)
            if d > 2:
                bad += 1
                box = [min(box[0], x), min(box[1], y), max(box[2], x), max(box[3], y)]
    share = bad / (web.size[0] * web.size[1])
    ok = share <= 0.005
    fail |= not ok
    # The box of the pixels that differ, in the pixels of the window (the
    # poster is at scale 2), says which part of the window changed.
    where = f", in the box {box[0] // 2},{box[1] // 2} to {box[2] // 2},{box[3] // 2} of the window" if bad else ""
    print(("ok" if ok else "FAIL") + f" ({scheme}): {name} is live and equals its poster: {share*100:.3f} % of the pixels differ by more than 2 levels, worst {worst}{where}")
    # ZTK_SITE_KEEP=DIR keeps the live picture and a map of the pixels
    # that differ (white) of each failed card.
    keep = os.environ.get("ZTK_SITE_KEEP")
    if keep and not ok:
        os.makedirs(keep, exist_ok=True)
        web.save(f"{keep}/{name}-{scheme}-live.png")
        Image.eval(ImageChops.difference(web, ref).convert("L"), lambda v: 255 if v > 2 else 0).save(f"{keep}/{name}-{scheme}-diff.png")
c = r.get("checks", {})
for key, want in (("count", "1"), ("name", None), ("notify", "1"), ("sheet", "500 =B2*2 1000")):
    got = c.get(key)
    ok = got is not None and (want is None and got.endswith("Ada") or got == want)
    fail |= not ok
    print(("ok" if ok else "FAIL") + f" ({scheme}): the live demo answers input: {key} = {got!r}")
sys.exit(fail)
PY
done
# The size check.
for scheme in light dark; do
    for win in 1440,900 1280,800 390,844; do
        for dpr in 1 2 3; do
            "$py" - "$work/size-$scheme-$win-$dpr.json" "$work/site/assets/shots" "$scheme" "$win" "$dpr" <<'PY' || failed_test "size-$scheme-$(echo "$win" | tr , x)-$dpr"
import json, sys, base64, io
from PIL import Image
r = json.load(open(sys.argv[1]))
shots, scheme, win, dpr = sys.argv[2], sys.argv[3], sys.argv[4], float(sys.argv[5])
tag = f"({scheme}, {win.replace(',', 'x')}, ratio {dpr:g})"
bad = []
def near(a, b, tol):
    return abs(a - b) <= tol
def compare(png, poster):
    web = Image.open(io.BytesIO(base64.b64decode(png.split(",", 1)[1]))).convert("RGB")
    ref = Image.open(poster).convert("RGB")
    if web.size != ref.size:
        return 1.0
    a, b = web.load(), ref.load()
    n = sum(max(abs(p - q) for p, q in zip(a[x, y], b[x, y])) > 2 for y in range(web.size[1]) for x in range(web.size[0]))
    return n / (web.size[0] * web.size[1])
play = r.get("play") or {}
if not play:
    bad.append("the page gave no result")
for name, p in play.items():
    if not p:
        bad.append(f"play {name}: no result"); continue
    pw, ph = Image.open(f"{shots}/{name}-{scheme}.png").size
    cw, ch = p["css"]
    sw, sh = p["store"]
    if not (near(cw, pw / 2, 1) and near(ch, ph / 2, 1)):
        bad.append(f"play {name}: CSS size {cw:g}x{ch:g}, poster {pw // 2}x{ph // 2}")
    if not (near(sw, cw * dpr, 1.5) and near(sh, ch * dpr, 1.5)):
        bad.append(f"play {name}: backing store {sw}x{sh} for CSS {cw:g}x{ch:g} at ratio {dpr:g}")
    if dpr == 2 and not bad:
        share = compare(p["png"], f"{shots}/{name}-{scheme}.png")
        if share > 0.005:
            bad.append(f"play {name}: {share * 100:.2f} % of the pixels differ from the poster")
cards = (r.get("cards") or {}).get("geom") or {}
if not cards:
    bad.append("the landing page gave no card")
for name, g in cards.items():
    pw, ph = g["poster"]
    cw, ch = g["css"]
    sw, sh = g["store"]
    if cw <= 0 or ch <= 0 or not near(cw / ch, pw / ph, 0.01 * pw / ph):
        bad.append(f"card {name}: CSS size {cw:g}x{ch:g} has another aspect ratio than the poster {pw}x{ph}")
    if cw > int(win.split(",")[0]):
        bad.append(f"card {name}: CSS width {cw:g} is wider than the page")
    if not (near(sw, cw * dpr, 1.5) and near(sh, ch * dpr, 1.5)):
        bad.append(f"card {name}: backing store {sw}x{sh} for CSS {cw:g}x{ch:g} at ratio {dpr:g}")
for b in bad:
    print(f"FAIL {tag}: {b}")
if not bad:
    print(f"ok {tag}: {len(play)} playground windows and {len(cards)} cards have the size and the aspect ratio of their posters")
sys.exit(1 if bad else 0)
PY
        done
    done
done
# The frame of the games of the Toys page: the wheel scrolls the page
# before a click, a click gives the keys, Escape gives them back, and
# the window stays inside its frame.
timeout 900 node "$root/tests/toy-keys.mjs" "$browser" "$work/profile-keys" "http://127.0.0.1:$port/toys/" \
    --enable-unsafe-webgpu --use-angle=vulkan --enable-features=Vulkan --use-vulkan=swiftshader \
    --disable-gpu-vsync --disable-frame-rate-limit || failed_test toy-keys
# The games on a phone: the lines of tests/touch.mjs, which started
# at the top.
wait "$touch" || failed_test touch
cat "$work/touch.log"
# The panel of Inspect: in view and off its widget, at three widths.
timeout 180 node "$root/tests/inspect.mjs" "$browser" "$work/profile-inspect" "http://127.0.0.1:$port/widgets/basic/" \
    --use-angle=swiftshader --enable-unsafe-swiftshader || failed_test inspect
timeout 180 node "$root/tests/debug-form.mjs" "$browser" "$work/profile-form" "http://127.0.0.1:$port/debugging/form/" \
    --use-angle=swiftshader --enable-unsafe-swiftshader || failed_test debug-form
# The Output panel of the playground: the lines of puts, an error line,
# Clear, a new run, the cap, and no line of a script in the console
# (tests/playground-output.mjs).
timeout 180 node "$root/tests/playground-output.mjs" "$browser" "$work/profile-output" "http://127.0.0.1:$port/play/" \
    --use-angle=swiftshader --enable-unsafe-swiftshader || failed_test playground-output
# Each example of the playground runs in its compute and memory limits,
# and the parameters example=none and colorspace of the link
# (tests/playground-examples.mjs).
timeout 900 node "$root/tests/playground-examples.mjs" "$browser" "$work/profile-examples" "http://127.0.0.1:$port/play/" \
    --use-angle=swiftshader --enable-unsafe-swiftshader || failed_test playground-examples
# The color theme: the forced theme Dark on a light system gives a dark
# page and the dark pictures (tests/theme.mjs).
timeout 90 node "$root/tests/theme.mjs" "$browser" "$work/profile-theme" "http://127.0.0.1:$port/" || failed_test theme
# The contrast of a code word, a link, and bold text in the head of a
# table, and of the selected code of a live demo, in the theme light and
# the theme dark (tests/contrast.mjs), on
# the Windows page, whose table head has the code word ZTK_RENDERER.
timeout 90 node "$root/tests/contrast.mjs" "$browser" "$work/profile-contrast" "http://127.0.0.1:$port/platforms/windows/" || failed_test contrast
# The fonts: each page of the site, the playground too, uses Inter as the
# font of the body, and no request to the site fails (tests/pages.mjs).
# A redirect page has no body, and aspect.html is the page of a test.
pages="$(cd "$work/site" && find . -name '*.html' ! -name aspect.html | sed 's|^\./||' | sort | while read -r p; do grep -q 'http-equiv="refresh"' "$p" || echo "$p"; done)"
# shellcheck disable=SC2086
SITE_JOBS="$jobs" timeout 900 node "$root/tests/pages.mjs" "$browser" "$work/profile-fonts" "http://127.0.0.1:$port/" fonts $pages > "$work/fonts.txt" || { grep -v '^ok' "$work/fonts.txt"; failed_test fonts; }
echo "fonts: $(grep -c '^ok' "$work/fonts.txt") pages use Inter and have no failed request"
# The fit of the playground: the whole window of each example shows in
# the preview at 1280x800, 1024x700, and 390x844.
timeout 900 node "$root/tests/pages.mjs" "$browser" "$work/profile-fit" "http://127.0.0.1:$port/" fit 1280x800,1024x700,390x844 > "$work/fit.txt" || { grep -v '^ok' "$work/fit.txt"; failed_test fit; }
echo "fit: $(grep -c '^ok' "$work/fit.txt") examples show their whole window in the preview"
# No flicker and no shift (ztk#715): the widget grid and two widget pages
# load on a slow network, with the system scheme light and the theme of
# the button Auto, and with a dark system and the theme Light. The layout
# shift must be 0. In the box of each picture a frame may be empty or the
# final picture, and the poster of a live demo stays until the canvas
# replaces it with the same picture (tests/flicker.mjs, flicker.py).
for page in widgets/ widgets/basic/ widgets/entry/; do
    for pair in light:auto dark:light; do
        ZTK_FLICKER_SCHEME="${pair%:*}" ZTK_FLICKER_THEME="${pair#*:}" ZTK_BROWSER_TIMEOUT_MS=170000 \
            timeout 180 node "$root/tests/flicker.mjs" "$browser" "$work/profile-flicker" "http://127.0.0.1:$port/${page}index.html" \
            --use-angle=swiftshader --enable-unsafe-swiftshader > "$work/flicker.json"
        "$py" "$root/tests/flicker.py" "$work/flicker.json" "$page $pair" || failed_test "flicker-${page%/}-${pair%:*}"
        rm -rf "$work/profile-flicker"
    done
done
[ "$fail" = 0 ] || echo "FAIL: these tests failed:$failed"
exit "$fail"
