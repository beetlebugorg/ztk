#!/bin/sh
# Checks ztk::snapshot, ztk::tree, and ztk::debug in the web build
# (ztk#798): tests/websnapshot/app.tcl on a page with each renderer
# (webgpu, webgl2, cpu) and in a web worker with no page gives the same
# answers as on the desktop. The snapshot draws the scene with the CPU
# renderer of the module, so its PNG is the same bytes. On the page, the
# calls picture() and widgets() of ztk.js give the PNG and the tree too.
# On Linux Chrome draws with SwiftShader, which it brings with it, so a
# machine with no graphics card has WebGPU and WebGL 2 too. The page asks
# the browser itself, without ztk, for the renderer. A renderer that the
# browser does not have is a skip with one line, and a failure at GitHub
# (CI=true), where the browser has all of them. A renderer that the
# browser has and ztk does not get is a failure.
#
#   tests/web-snapshot.sh
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
browser=""
for b in chromium chromium-browser google-chrome; do
    command -v "$b" >/dev/null 2>&1 && { browser="$b"; break; }
done
mac_chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
[ -z "$browser" ] && [ "$(uname -s)" = Darwin ] && [ -x "$mac_chrome" ] && browser="$mac_chrome"
[ -n "$browser" ] || { echo "SKIP: no headless browser (chromium) on the path"; exit 77; }
[ -f "$root/zig-out/web/ztk.wasm" ] || { echo "SKIP: build the web files first: zig build wasm"; exit 77; }
[ -x "$root/zig-out/bin/ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
command -v node >/dev/null 2>&1 || { echo "SKIP: node is not on the path (tests/browser.mjs needs it)"; exit 77; }
work="$(mktemp -d)"
site="$work/site"
mkdir "$site"
cp -R "$root/zig-out/web/." "$site/"
cp "$root/tests/websnapshot/app.tcl" "$root/tests/websnapshot/worker.js" "$root/tests/websnapshot/page.html" "$site/"

# The answers on the desktop, one line each: the key, a tab, the value.
# The run uses the virtual clock, as the checks of the reference do.
# With the real clock, the default of a headless run since 461b6893,
# the diff of the desktop counts each pixel of the button (842), and the
# web build counts only the pixels of the new digit (288).
cat > "$work/native.tcl" <<'TCL'
source [lindex $argv 0]
foreach k {snap snapf tree geometry pixel diff} { puts "$k\t[dict get $::out $k]" }
exit
TCL
# The app of the page has the name ztk, so "." has the class Ztk; the
# desktop names it after the script (as wish does), so -name gives it the
# same name.
"$root/zig-out/bin/ztk" --headless --clock virtual -name ztk "$work/native.tcl" "$root/tests/websnapshot/app.tcl" > "$work/native.txt" 2>/dev/null

port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
"$root/zig-out/bin/ztk" --headless --allow socket,event "$root/tools/serve.tcl" "$port" "$site" >/dev/null 2>&1 &
server=$!
trap 'kill $server 2>/dev/null; wait $server 2>/dev/null; rm -rf "$work"' EXIT
sleep 1
# The flags of tests/web.sh. WebGPU needs Vulkan, on macOS it is Metal.
# --enable-unsafe-swiftshader lets Chrome use SwiftShader on a computer
# with no graphics card, as the other tests of the web build ask.
gpu=""
[ "$(uname -s)" = Darwin ] || gpu="--use-angle=vulkan --enable-features=Vulkan --use-vulkan=swiftshader --enable-unsafe-swiftshader"
for run in webgpu webgl2 cpu worker; do
    case $run in worker) q="worker=1" ;; *) q="renderer=$run" ;; esac
    # $gpu has several flags on purpose.
    # shellcheck disable=SC2086
    ZTK_BROWSER_VIEWPORT=400x300x1 ZTK_BROWSER_TIMEOUT_MS=60000 timeout 90 node "$root/tests/browser.mjs" "$browser" "$work/profile-$run" \
        "http://127.0.0.1:$port/page.html?$q" --enable-unsafe-webgpu $gpu > "$work/$run.json"
done

python3 -I - "$work" <<'PY'
import json, sys, os
work = sys.argv[1]
native = dict(line.rstrip("\n").split("\t", 1) for line in open(os.path.join(work, "native.txt")))
fail = 0
def check(ok, what):
    global fail
    print(("ok" if ok else "FAIL") + ": " + what)
    fail += not ok
check(len(native) == 6 and native["pixel"] == "255 0 0", "the desktop answers (%s)" % native.get("pixel"))
def tree_rows(text):
    rows = []
    for item in text[1:-1].split("} {"):
        p = item.split()
        rows.append({"path": p[0], "class": p[1], "x": int(p[2]), "y": int(p[3]), "width": int(p[4]), "height": int(p[5]), "mapped": p[6] == "1"})
    return rows
for run in ("webgpu", "webgl2", "cpu", "worker"):
    try:
        r = json.load(open(os.path.join(work, run + ".json")))
    except ValueError:
        r = {}
    if not r:
        check(False, "%s: the page gave no result" % run)
        continue
    # The question can fail once and ztk still get the renderer: then the
    # answers count.
    if r.get("browserHas") is False and not r.get("renderer"):
        if os.environ.get("CI"):
            check(False, "%s: the browser does not have it, and at GitHub it must (%s)" % (run, r.get("browser", "")))
        else:
            print("SKIP: %s: the browser does not have it" % run)
        continue
    if r.get("error"):
        check(False, "%s: %s" % (run, r["error"]))
        continue
    if run != "worker" and r.get("renderer") != run:
        check(False, "%s: the page has the renderer %s" % (run, r.get("renderer")))
        continue
    for k in ("snap", "snapf", "tree", "geometry", "pixel", "diff"):
        check(r.get(k) == native[k], "%s: %s as on the desktop%s" % (run, k, "" if r.get(k) == native[k] else ": %r" % (r.get(k) or "")[:120]))
    if run != "worker":
        check(r.get("picture") == native["snapf"], "%s: picture() is the PNG of ztk::snapshot" % run)
        want = tree_rows(r.get("treeNow", "{}"))
        check(r.get("widgets") == want, "%s: widgets() is ztk::tree%s" % (run, "" if r.get("widgets") == want else ": %r" % r.get("widgets")))
        check(r.get("badPath") == 'ztk: bad window path name ".nope"', "%s: picture() of no widget is an error: %s" % (run, r.get("badPath")))
sys.exit(1 if fail else 0)
PY
