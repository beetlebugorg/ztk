#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs tests/fake-native.tcl in ztk --headless --fake-native ios and
# android: the native UI of an app with no Simulator and no emulator
# (ztk#918). Also checks that --fake-native needs --headless and a known
# platform.
# Use: tests/fake-native.sh [ztk program]
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
fail=0
for ns in ios android; do
    if out=$("$ztk" --headless --fake-native "$ns" "$root/tests/fake-native.tcl" 2>&1) && echo "$out" | grep -q "^done 0 failures"; then
        echo "ok: $ns ($(echo "$out" | grep -c '^ok'))"
    else
        echo "FAIL: $ns"; echo "$out"; fail=1
    fi
done
for bad in "--fake-native ios" "--headless --fake-native web"; do
    # shellcheck disable=SC2086
    if "$ztk" $bad "$root/tests/fake-native.tcl" > /dev/null 2>&1; then
        echo "FAIL: ztk $bad runs"; fail=1
    else
        echo "ok: ztk $bad fails"
    fi
done
exit $fail
