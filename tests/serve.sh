#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Runs tests/serve.mjs: `ztk serve` on the form of tests/serve/form.tcl
# in a headless Chromium, with typed text, clicks, and the checks of
# Host and Origin.
# Use: tests/serve.sh [ztk]
# Exit status: 0 pass, 1 fail, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
browser=""
for b in chromium chromium-browser google-chrome; do
    command -v "$b" >/dev/null 2>&1 && { browser="$b"; break; }
done
[ -n "$browser" ] || { echo "SKIP: no headless browser (chromium) on the path"; exit 77; }
command -v node >/dev/null 2>&1 || { echo "SKIP: node is not on the path"; exit 77; }
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
timeout 90 node "$root/tests/serve.mjs" "$browser" "$ztk" "$work/profile"
