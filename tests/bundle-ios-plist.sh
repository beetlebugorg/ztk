#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Bundles a project for iOS and reads the Info.plist that ztk bundle
# writes (ztcl#1141): with `allow {audio}` and `targets {ios {background
# audio}}` it has UIBackgroundModes with audio, and with no background
# it has no UIBackgroundModes. The runtime is a stub: the header of a
# 64-bit Mach-O with no load command, as only the plist is checked. On a
# computer that is not a Mac the app is not signed; on a Mac, --no-sign.
# Use: tests/bundle-ios-plist.sh [ztk]
set -eu
ztk="$(cd "$(dirname "${1:-zig-out/bin/ztk}")" && pwd)/$(basename "${1:-zig-out/bin/ztk}")"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
# mach_header_64: MH_MAGIC_64, arm64, executable, no load command.
printf '\317\372\355\376\014\000\000\001\000\000\000\000\002\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000' > "$dir/runtime"
mkdir "$dir/proj"
echo 'puts hi' > "$dir/proj/main.tcl"
check() {
    # check TARGET BACKGROUND WANT: WANT is yes or no.
    cat > "$dir/proj/ztcl.project" <<PROJ
format   1
kind     app
name     drum
version  0.1.0
main     main.tcl
allow    {audio event}
targets  {ios {$2}}
PROJ
    rm -rf "$dir/proj/out.app"
    (cd "$dir/proj" && "$ztk" bundle --no-sign --target "$1" --runner "$dir/runtime" -o out.app) 2>"$dir/err" || {
        echo "bundle-ios-plist: $1 {$2}: ztk bundle failed:" >&2
        cat "$dir/err" >&2
        exit 1
    }
    plist="$dir/proj/out.app/Info.plist"
    if grep -q '<key>UIBackgroundModes</key>' "$plist"; then got=yes; else got=no; fi
    if [ "$got" != "$3" ]; then
        echo "bundle-ios-plist: $1 {$2}: UIBackgroundModes: got $got, want $3" >&2
        exit 1
    fi
    if [ "$3" = yes ]; then
        tr -d '\t\n' < "$plist" | grep -q '<key>UIBackgroundModes</key><array><string>audio</string></array>' || {
            echo "bundle-ios-plist: $1 {$2}: UIBackgroundModes has no audio" >&2
            exit 1
        }
    fi
}
for target in aarch64-ios aarch64-ios-simulator; do
    check "$target" "background audio" yes
    check "$target" "" no
done
echo "bundle-ios-plist: ok"
