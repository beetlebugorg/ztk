#!/bin/sh
# Tests the decode of JPEG, WebP, and AVIF by the browser in the web
# build (ztk#851) in a headless Chromium. The module waits in a JSPI
# suspension while the browser decodes, so `image create photo` gives its
# image at once, as in the native build. The test compares the size and
# three pixels of each image with the native decoders of ztk (JPEG and
# WebP, within 8 for each channel); AVIF has no native decoder, so its
# red and blue halves are checked within 40. It also checks a timer
# callback in a vwait, bytes that no decoder reads, and an eval that
# cannot suspend (the error of a build with no decoder). An app bundle
# (ztk bundle --target wasm) has its images decoded before its script
# starts, so a synchronous eval finds them too.
#
#   tests/web-decode.sh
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
data="$root/src/base/codecs/testdata"

# The bytes of each file in base64, and the native result of each.
python3 -I - "$data" "$site/files.json" <<'PY'
import base64, json, sys, os
d, out = sys.argv[1], sys.argv[2]
files = {f: base64.b64encode(open(os.path.join(d, f), "rb").read()).decode() for f in ("red-blue.jpg", "test.webp", "red-blue.avif")}
# A JPEG start with no image after it.
files["bad.jpg"] = base64.b64encode(b"\xff\xd8\xff\xe0" + b"\x00" * 60).decode()
json.dump(files, open(out, "w"))
PY
cat > "$work/native.tcl" <<'TCL'
foreach f {red-blue.jpg test.webp} {
    set fh [open [file join [lindex $argv 0] $f] rb]
    set b [read $fh]
    close $fh
    image create photo i -data $b
    puts "$f\t[image width i] [image height i] [i get 0 0] [i get [expr {[image width i] - 1}] 0] [i get 3 3]"
    image delete i
}
exit
TCL
"$root/zig-out/bin/ztk" --headless --allow file,channels "$work/native.tcl" "$data" > "$work/native.txt"

# An app bundle with two images.
mkdir "$work/app"
cp "$data/red-blue.jpg" "$data/test.webp" "$work/app/"
cat > "$work/app/main.tcl" <<'TCL'
image create photo a -file [file join [file dirname [info script]] red-blue.jpg]
set ::main "[image width a] [image height a] [a get 0 0]"
TCL
(cd "$work/app" && "$root/zig-out/bin/ztk" bundle --target wasm --runner "$root/zig-out/web/ztk.wasm" -o "$site/app.wasm" main.tcl red-blue.jpg test.webp) || { echo "FAIL: ztk bundle"; exit 1; }
cat > "$site/bundle.html" <<'HTML'
<!doctype html>
<meta charset="utf-8">
<div id="host" style="width:320px;height:200px"></div>
<script type="module">
import { mount } from "./ztk.js";
const res = {};
try {
  const app = await mount(document.getElementById("host"), { wasm: "app.wasm", log: () => {} });
  res.main = app.eval("set ::main").result;
  res.sync = app.eval("image create photo b -file //zipfs:/app/test.webp; return \"[image width b] [image height b] [b get 0 0]\"").result;
} catch (e) {
  res.error = String(e);
}
const out = document.createElement("pre");
out.id = "result";
out.textContent = JSON.stringify(res);
document.body.append(out);
</script>
HTML
cat > "$site/decode.html" <<'HTML'
<!doctype html>
<meta charset="utf-8">
<canvas id="c" width="320" height="200"></canvas>
<script type="module">
import { start } from "./ztk.js";
const res = { jspi: typeof WebAssembly.Suspending === "function" };
try {
  const app = await start(document.getElementById("c"), { log: () => {} });
  const files = await (await fetch("files.json")).json();
  const probe = (name) => `if {[catch {image create photo i -data {${files[name]}}} m]} { set r "ERR $m" } else { set r "[image width i] [image height i] [i get 0 0] [i get [expr {[image width i] - 1}] 0] [i get 3 3]"; image delete i }; set r`;
  for (const name of Object.keys(files)) res[name] = (await app.evalAsync(probe(name))).result;
  res.timer = (await app.evalAsync(`after 5 { set ::r [catch {image create photo t -data {${files["red-blue.jpg"]}}}] }; vwait ::r; list $::r [image width t]`)).result;
  res.sync = app.eval(probe("red-blue.jpg")).result;
} catch (e) {
  res.error = String(e);
}
const out = document.createElement("pre");
out.id = "result";
out.textContent = JSON.stringify(res);
document.body.append(out);
</script>
HTML

port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
"$root/zig-out/bin/ztk" --headless --allow socket,event "$root/tools/serve.tcl" "$port" "$site" >/dev/null 2>&1 &
server=$!
trap 'kill $server 2>/dev/null; rm -rf "$work"' EXIT
sleep 1
ZTK_BROWSER_VIEWPORT=400x300x1 ZTK_BROWSER_TIMEOUT_MS=60000 timeout 90 node "$root/tests/browser.mjs" "$browser" "$work/profile" \
    "http://127.0.0.1:$port/decode.html" > "$work/result.json"
ZTK_BROWSER_VIEWPORT=400x300x1 ZTK_BROWSER_TIMEOUT_MS=60000 timeout 90 node "$root/tests/browser.mjs" "$browser" "$work/profile-b" \
    "http://127.0.0.1:$port/bundle.html" > "$work/bundle.json"

python3 -I - "$work/result.json" "$work/native.txt" "$work/bundle.json" <<'PY'
import base64, json, sys
r = json.load(open(sys.argv[1]))
b = json.load(open(sys.argv[3]))
native = dict(line.rstrip("\n").split("\t") for line in open(sys.argv[2]))
fail = 0
def check(ok, what):
    global fail
    print(("ok" if ok else "FAIL") + ": " + what)
    fail += not ok
def nums(s):
    try:
        return [int(x) for x in s.split()]
    except ValueError:
        return None
if r.get("error") or not r.get("jspi"):
    check(False, "the page runs with JSPI (%r)" % r)
    sys.exit(1)
for f in ("red-blue.jpg", "test.webp"):
    got, want = nums(r.get(f, "")), nums(native[f])
    ok = got is not None and got[:2] == want[:2] and all(abs(a - b) <= 8 for a, b in zip(got[2:], want[2:]))
    check(ok, "%s as the native decoder: %s (native %s)" % (f, r.get(f), native[f]))
got = nums(r.get("red-blue.avif", ""))
ok = got is not None and got[:2] == [16, 8] and all(abs(a - b) <= 40 for a, b in zip(got[2:5], (255, 0, 0))) \
    and all(abs(a - b) <= 40 for a, b in zip(got[5:8], (0, 0, 255)))
check(ok, "red-blue.avif: red on the left, blue on the right: %s" % r.get("red-blue.avif"))
# In Tcl 9.1 mode, as Tk 9.1, data that no format reads goes to the list
# format of colors, and its first word is no color.
bad = base64.b64encode(b"\xff\xd8\xff\xe0" + b"\x00" * 60).decode()
check(r.get("bad.jpg") == "ERR invalid color name \"%s\"" % bad, "bytes that no decoder reads: %r" % r.get("bad.jpg"))
check(r.get("timer") == "0 16", "a timer callback in a vwait decodes: %r" % r.get("timer"))
check(r.get("sync") == "ERR couldn't recognize image data", "an eval that cannot suspend has no decoder: %r" % r.get("sync"))
jpg, webp = nums(native["red-blue.jpg"]), nums(native["test.webp"])
check(nums(b.get("main", "")) == jpg[:5], "the main script of a bundle reads its JPEG: %r" % b)
check(nums(b.get("sync", "")) == webp[:5], "a synchronous eval reads a WebP of the bundle: %r" % b.get("sync"))
sys.exit(1 if fail else 0)
PY
