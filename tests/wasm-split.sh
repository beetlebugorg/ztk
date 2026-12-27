#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks tools/wasm-split.zig (ztk#845) on a small module: it builds
# tests/wasm-split/app.zig, splits it, and runs both forms in Node.js with
# the same calls. It also checks the errors of a bad spec. It needs the
# packages of the build (zig build --fetch) and `node`.
# Use: tests/wasm-split.sh
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
command -v node >/dev/null 2>&1 || { echo "SKIP: no node"; exit 77; }
cd "$root"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
zig build wasm-split-tool --prefix "$work"
tool="$work/bin/wasm-split"
zig build-obj tests/wasm-split/app.zig -target wasm32-freestanding -OReleaseSmall --cache-dir "$work/cache" -femit-bin="$work/app.o"
zig wasm-ld --export-dynamic --no-entry --stack-first -z stack-size=65536 --emit-relocs -o "$work/app.wasm" "$work/app.o"
printf '# A part.\npart far\nseed far.\nguard far.checked app.guardFar\n' >"$work/spec"
: >"$work/none"
"$tool" "$work/spec" load_part "$work/app.wasm" "$work/split"
"$tool" "$work/none" load_part "$work/app.wasm" "$work/whole"
node tests/wasm-split/run.mjs "$work/whole" "$work/split"
bad() { # SPEC MESSAGE
    printf "$1" >"$work/bad"
    if "$tool" "$work/bad" load_part "$work/app.wasm" "$work/out" >"$work/log" 2>&1 || ! grep -q "$2" "$work/log"; then
        echo "FAIL: the spec '$1' gave: $(cat "$work/log")"
        exit 1
    fi
    echo "ok: a bad spec: $2"
}
bad 'seed far.\n' 'a line is not'
bad 'part x\nseed nothing.\n' 'the part x has no function'
bad 'part far\nseed far.\nguard far.checked no.such\n' 'NoGuard'
zig wasm-ld --export-dynamic --no-entry -o "$work/app.wasm" "$work/app.o"
bad 'part far\nseed far.\n' 'NoRelocations'
