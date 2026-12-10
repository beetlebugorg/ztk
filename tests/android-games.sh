#!/bin/sh
# Bundles each game of docs/toys/ into an APK with `ztk bundle`, from its
# native main (docs/toys/native/NAME.tcl), the game with no change, and
# the host of a game that needs it, and plays it on the running emulator
# or device through tests/android-device.sh: a screenshot of the title, A
# to start, the right arrow held for 2 seconds, and a screenshot of the
# play.
#
#   tests/android-games.sh [-s SERIAL] [ztk] [target]
#
# It needs the runtime of the target next to the ztk program
# (`zig build android -Dtarget=...`). The target is x86_64-linux-android
# (default, for the emulator on an x86-64 computer) or
# aarch64-linux-android (an arm64 device). The screenshots and the logs
# go to zig-out/android-games/.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
serial=""
if [ "${1:-}" = -s ]; then serial=$2; shift 2; fi
ztk=${1:-zig-out/bin/ztk}
target=${2:-x86_64-linux-android}
out=zig-out/android-games
mkdir -p "$out"
fail=0
for game in docs/toys/*.tcl; do
    name=$(basename "$game" .tcl)
    pkg=org.ztk.toy.$name
    # A game on ztk::game has no host (docs/toys/native/NAME.tcl).
    host=""
    grep -q toyhost.tcl "docs/toys/native/$name.tcl" && host=docs/toys/native/toyhost.tcl
    "$ztk" bundle -o "$out/$name.apk" --target "$target" --id "$pkg" --name "$name" \
        "docs/toys/native/$name.tcl" "$game" $host
    echo "== $name"
    if ! sh tests/android-device.sh ${serial:+-s "$serial"} -o "$out" "$out/$name.apk" "$pkg" \
        wait 1500 shot "$name-title" tap a wait 1500 hold right 2000 shot "$name-play"; then
        fail=1
    fi
done
exit $fail
