#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks that a bundle of `ztk bundle --target web` starts in a headless
# Chromium with --virtual-time-budget, as a screenshot tool runs it
# (ztk#2261). A bundle turns on the files, and the start reads the saved
# files of /appdata from IndexedDB. The virtual time does not wait for
# IndexedDB, so the budget ended before the read, and mount never
# resolved. The page mounts the bundle with a script, and writes the log
# lines and "mounted" into the DOM. The test reads the DOM with
# --dump-dom, in a new profile each time. The run with ?stall gives the
# page an IndexedDB that never answers, so the check does not depend on
# the race of the budget and the read.
# Use: tests/web-vtime.sh      (after: zig build, zig build wasm)
# Exit status: 0 pass, 1 fail, 77 when a tool or the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
wasm="$root/zig-out/web/ztk.wasm"
[ -x "$ztk" ] && [ -f "$wasm" ] || { echo "SKIP: build first: zig build && zig build wasm"; exit 77; }
browser=""
for b in chromium chromium-browser google-chrome; do
    command -v "$b" >/dev/null 2>&1 && { browser="$b"; break; }
done
[ -n "$browser" ] || { echo "SKIP: no headless browser (chromium) on the path"; exit 77; }
command -v unzip >/dev/null 2>&1 || { echo "SKIP: no unzip"; exit 77; }
command -v python3 >/dev/null 2>&1 || { echo "SKIP: no python3"; exit 77; }
work="$(mktemp -d)"
server=""
cleanup() {
    [ -n "$server" ] && kill "$server" 2>/dev/null
    rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/app"
printf 'label .l -text "From the bundle"; pack .l\nputs "bundle ran"\n' >"$work/app/main.tcl"
(cd "$work/app" && "$ztk" bundle --target web --runner "$wasm" -o "$work/out/Vtime.zip" main.tcl) >"$work/log" 2>&1 || {
    cat "$work/log" >&2
    exit 1
}
(cd "$work/out" && unzip -q Vtime.zip)
cat >"$work/out/Vtime/vtime.html" <<'HTML'
<!DOCTYPE html>
<html><body><div id="app" style="width:200px;height:80px"></div><pre id="out"></pre>
<script type="module">
import { mount } from "./ztk.js";
// ?stall: an IndexedDB that never answers, as under virtual time on
// macOS, where the budget ends before the read.
if (location.search.includes("stall")) indexedDB.open = () => ({});
const out = document.getElementById("out");
const log = (t) => { out.textContent += t + "\n"; };
mount(document.getElementById("app"), { wasm: "Vtime.wasm", size: "fill", renderer: "cpu", log, script: "puts hello" })
  .then(() => log("mounted"), (e) => log("failed: " + e));
</script></body></html>
HTML
port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
"$ztk" --headless --allow socket,event "$root/tools/serve.tcl" "$port" "$work/out/Vtime" >/dev/null 2>&1 &
server=$!
i=0
until python3 -I -c "import socket; socket.create_connection(('127.0.0.1',$port),1)" 2>/dev/null; do
    i=$((i + 1)); [ $i -gt 50 ] && { echo "web-vtime: the server did not start" >&2; exit 1; }
    sleep 0.1
done
fail=0
for run in 10000 3000 10000:stall; do
    budget="${run%%:*}"
    query=""; case "$run" in *:stall) query="?stall" ;; esac
    prof="$work/prof-$(echo "$run" | tr : -)"
    dom="$(timeout 60 "$browser" --headless=new --no-sandbox --disable-gpu --no-first-run --user-data-dir="$prof" \
        --virtual-time-budget=$budget --dump-dom "http://127.0.0.1:$port/vtime.html$query" 2>/dev/null)"
    text="$(printf '%s' "$dom" | sed -n '/<pre id="out">/,/<\/pre>/p' | sed 's/<\/pre>.*//' | tr '\n' ' ')"
    case "$text" in
        *hello*"bundle ran"*mounted*) echo "ok: a bundle starts with --virtual-time-budget=$budget $query" ;;
        *) echo "FAIL: a bundle does not start with --virtual-time-budget=$budget $query: $(printf '%s' "$text" | cut -c1-300)"; fail=1 ;;
    esac
done
exit $fail
