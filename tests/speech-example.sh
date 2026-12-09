#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Runs the checks of tests/speech-example.tcl on examples/speech/main.tcl
# in ztk --headless, with a WAV file in place of the microphone and the
# model whisper-tiny (154 MB) in a cache folder of its own: CACHE, or a
# temp folder. A cache with no whisper-tiny gets it from Hugging Face
# first. The WAV file is WAV, or a sentence that `say` speaks on macOS.
# A ReleaseFast ztk gives the live text in a few seconds; a Debug ztk
# takes about a minute. With OUT, the pictures of the steps go there.
# Use: tests/speech-example.sh [ztk program] [CACHE] [WAV] [OUT]
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cache="${2:-$tmp/cache}"
wav="${3:-}"
net='allow=huggingface.co:443,*.hf.co:443'
if [ -z "$wav" ]; then
    command -v say > /dev/null || { echo "SKIP: give a WAV file (16-bit, mono, 16 kHz), or run on macOS for say"; exit 77; }
    wav="$tmp/speech.wav"
    say -o "$wav" --data-format=LEI16@16000 "The quick brown fox jumps over the lazy dog. Then it takes a nap in the sun."
fi
if [ ! -f "$cache/whisper-tiny/model.safetensors" ]; then
    mkdir -p "$cache"
    printf 'package require ztcl::speech\nztcl::speech cache {%s}\nztcl::speech fetch whisper-tiny\nexit\n' "$cache" > "$tmp/fetch.tcl"
    "$ztk" --headless --allow socket --net "$net" "$tmp/fetch.tcl" || { echo "SKIP: no network for whisper-tiny"; exit 77; }
fi
shots=""
if [ $# -ge 4 ]; then mkdir -p "$4"; shots="$4"; fi
code=0
"$ztk" --headless --size 760x640 "$root/examples/speech/main.tcl" \
    -cache "$cache" -config "$tmp/config" -wav "$wav" -scheme light \
    -test "$root/tests/speech-example.tcl" ${shots:+-shots "$shots"} > "$tmp/out.txt" 2>&1 || code=$?
cat "$tmp/out.txt"
# An error in the test file ends no run by itself: the last line says
# that each check ran.
if [ $code -ne 0 ] || ! grep -q '^speech-example.tcl: done$' "$tmp/out.txt"; then
    echo "FAIL: speech-example.sh (status $code)"
    exit 1
fi
echo "speech-example.sh: passed"
