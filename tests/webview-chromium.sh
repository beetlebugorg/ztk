#!/bin/sh
# Runs the contract and the input tests of ztk::webview with the Chromium
# engine (src/webview/cef.zig, ztk#1871) on the headless backend.
# The engine is the package `chromium` of `ztk get`: the newest version
# in the cache of the user, or with ZTK_CEF_TEST_DIR the folder of an
# unpacked package or of the Release and Resources of CEF (the folder
# with libcef.so, or with Chromium Embedded Framework.framework on
# macOS), which a home folder of the test gets. With neither, the test skips.
# Use: tests/webview-chromium.sh [ztk]      (after: zig build)
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
case "$(uname -s)" in
Linux) lib=libcef.so os=linux cache=cache ;;
Darwin) lib="Chromium Embedded Framework.framework" os=macos cache=Library/Caches ;;
*) echo "SKIP: the Chromium engine runs on Linux and macOS for now"; exit 77 ;;
esac
tmp="$(mktemp -d "${TMPDIR:-/tmp}/ztk-cef.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
if [ -n "${ZTK_CEF_TEST_DIR:-}" ]; then
    [ -e "$ZTK_CEF_TEST_DIR/$lib" ] || { echo "FAIL: no $lib in $ZTK_CEF_TEST_DIR"; exit 1; }
    arch=$(uname -m); case "$arch" in aarch64 | arm64) arch=aarch64 ;; *) arch=x86_64 ;; esac
    pkg="$tmp/$cache/ztk/packages/chromium/0.0.0/$arch-$os"
    mkdir -p "$pkg"
    src="$(cd "$ZTK_CEF_TEST_DIR" && pwd)"
    for e in "$src"/*; do ln -s "$e" "$pkg/"; done
    [ -e "$pkg/package.json" ] || echo '{"name":"chromium","version":"0.0.0"}' > "$pkg/package.json"
    export HOME="$tmp" XDG_CACHE_HOME="$tmp/cache"
elif ! "$ztk" get path chromium >/dev/null 2>&1; then
    echo "SKIP: no Chromium package: ztk get chromium, or ZTK_CEF_TEST_DIR=DIR"
    exit 77
fi
fail=0
for t in contract input chromium-scroll chromium-destroy; do
    printf 'option add *Webview.engine chromium\nsource {%s}\n' "$root/tests/webview/$t.tcl" > "$tmp/$t.tcl"
    # Freed memory gets a pattern, so a use after a free crashes (glibc).
    MALLOC_PERTURB_=51 ZTK_WEBVIEW_ENGINE=1 "$ztk" --headless --clock real --allow chromium "$tmp/$t.tcl" > "$tmp/out" 2>&1 || fail=1
    grep -v '^\[\|slow frame' "$tmp/out" | grep "FAIL\|webview \(contract\|input\|destroy\)\|^engine"
    grep -q "FAIL" "$tmp/out" && fail=1
    grep -q "engine: chromium" "$tmp/out" || [ "$t" = input ] || [ "$t" = chromium-scroll ] || { echo "FAIL: the engine is not chromium"; fail=1; }
done
[ "$fail" -eq 0 ] && echo "PASS: ztk::webview with Chromium"
exit "$fail"
