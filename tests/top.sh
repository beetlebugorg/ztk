#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the observe panel (ztk top) in ztk --headless:
# the snapshots of tests/top/fixture.jsonl (recorded from a ztk app with
# --observe) in each view and scheme, and hostile snapshots: bad JSON,
# wrong types, numbers out of range, a line over the limit, and escape
# and control bytes. No label may show a control character. With OUT,
# the pictures stay in OUT (default: a new folder that is deleted).
# Use: tests/top.sh [ztk program] [OUT]
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
if [ $# -ge 2 ]; then out="$2"; mkdir -p "$out"; else out="$(mktemp -d)"; trap 'rm -rf "$out"' EXIT; fi
fixture="$root/tests/top/fixture.jsonl"
fail=0
for view in overview frames; do
    for scheme in light dark; do
        flag=""; [ "$scheme" = dark ] && flag=--dark
        if ! "$ztk" --headless $flag --exit-after-frames 4 --screenshot "$out/top-$view-$scheme.png" \
            top -fixture "$fixture" -freeze 60 -view "$view" > "$out/log" 2>&1 || [ ! -s "$out/top-$view-$scheme.png" ]; then
            echo "FAIL: $view $scheme"; cat "$out/log"; fail=1
        else
            echo "ok: $view $scheme"
        fi
    done
done

got=$("$ztk" --headless top -fixture "$fixture" -freeze 60 -check 1 2>/dev/null)
case "$got" in
    "labels "*" control 0 samples 60") echo "ok: fixture: $got" ;;
    *) echo "FAIL: fixture: $got"; fail=1 ;;
esac

# The hostile snapshots, then one good line, so the panel draws.
h="$out/hostile.jsonl"
{
    echo '{"snapshot":'
    echo '[1,2,3]'
    echo '{"snapshot":{"program":42,"pid":"7","t":-5,"hz":1e400,"nodes":"x","ztk":[1]}}'
    printf '%s\n' '{"snapshot":{"program":"a\u001b[2J\u001b]52;c;eA==\u0007b\u009bc\nd\re","pid":99999999999999999999,"nodes":[{"id":1,"kind":"[exec rm]","name":"\u001b[31mred\u001b[0m [x] $y {z}","state":"busy;x","units":1.5,"units_s":-1,"mem":"9","caps":["file","a b","\u0007"],"proc":"p\u0000q\u0085","stack":["\u001b[1A",7],"wasm":[{"name":"\u009d","engine":"jit;"}]},5,null],"ztk":{"frames":"many","widgets":1e30,"frame":{"p50":"x"},"stages":{"paint":[1]}}}}'
    awk 'BEGIN { printf "{\"snapshot\":{\"program\":\""; for (i = 0; i < 4300000; i++) printf "x"; print "\"}}" }'
    tail -1 "$fixture"
    printf '%s\n' '{"snapshot":{"program":"end\u001b[0m","pid":1,"nodes":[{"id":1,"kind":"interp","name":"m\u009bain","state":"idle","units":1,"units_s":0,"mem":1,"mem_peak":1,"mem_limit":null,"gcs":0,"caps":[],"proc":"","line":0,"depth":0,"stack":[],"wasm":[]}]}}'
} > "$h"
for view in overview frames; do
    got=$("$ztk" --headless top -fixture "$h" -freeze 60 -view "$view" -check 1 2>/dev/null)
    case "$got" in
        "labels "*" control 0 samples 4") echo "ok: hostile $view: $got" ;;
        *) echo "FAIL: hostile $view: $got"; fail=1 ;;
    esac
done

# A fake service sends the hostile lines through the client of ztk top,
# then a good snapshot. The panel keeps running and shows no control
# character.
if command -v python3 >/dev/null; then
    # A short path: a socket path has at most about 100 bytes.
    sockdir=$(mktemp -d /tmp/ztktop.XXXXXX)
    sock="$sockdir/fake.sock"
    python3 -I "$root/tests/top/fake-service.py" "$sock" 5 "$fixture" > "$out/fake.log" 2>&1 &
    fake=$!
    for _ in 1 2 3 4 5 6 7 8 9 10; do [ -S "$sock" ] && break; sleep 0.2; done
    got=$("$ztk" --headless top "$sock" -freeze 5 -check 1 2>/dev/null)
    wait $fake || true
    rm -rf "$sockdir"
    case "$got" in
        # Two lines of the five are snapshots: the wrong types and the good one.
        "labels "*" control 0 samples 2") echo "ok: fake service: $got" ;;
        *) echo "FAIL: fake service: $got"; cat "$out/fake.log"; fail=1 ;;
    esac
else
    echo "SKIP: fake service: no python3"
fi
exit $fail
