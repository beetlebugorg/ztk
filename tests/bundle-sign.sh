#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the commands of a Developer ID signature and of the
# notarization of a Mac app (ztk#954): `ztk bundle --sign-dry-run`
# prints them in order and runs none, and the entitlements file next to
# the app has the entitlement of the JIT. No certificate is needed.
# Use: tests/bundle-sign.sh [ztk] [macOS runner]   (the runner on a host
# that is not a Mac, such as a Linux ztk with --target aarch64-macos)
set -eu
ztk="$(cd "$(dirname "${1:-zig-out/bin/ztk}")" && pwd)/$(basename "${1:-zig-out/bin/ztk}")"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
printf 'puts hi\nexit\n' > "$dir/app.tcl"
runner=""
[ -n "${2:-}" ] && runner="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
set -- --mac-identity "Developer ID Application: A (T)" --notarize notary --sign-dry-run
if [ -n "$runner" ]; then set -- "$@" --target aarch64-macos --runner "$runner"; fi
out="$(cd "$dir" && "$ztk" bundle -o Hi.app "$@" app.tcl 2>&1)"
want="codesign --force --options runtime --timestamp --entitlements Hi.app.entitlements --sign 'Developer ID Application: A (T)' Hi.app
ditto -c -k --keepParent Hi.app Hi.zip
xcrun notarytool submit Hi.zip --keychain-profile notary --wait
xcrun stapler staple Hi.app"
if [ "$out" != "$want" ]; then
    printf 'bundle-sign: got:\n%s\nwant:\n%s\n' "$out" "$want" >&2
    exit 1
fi
grep -q com.apple.security.cs.allow-jit "$dir/Hi.app.entitlements" || { echo "bundle-sign: no JIT entitlement" >&2; exit 1; }
# --notarize needs an identity.
if "$ztk" bundle -o "$dir/No.app" --notarize notary "$dir/app.tcl" >/dev/null 2>&1; then
    echo "bundle-sign: --notarize with no identity did not fail" >&2
    exit 1
fi
echo "bundle-sign: ok"
