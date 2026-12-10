#!/bin/sh
# Tests `ztk runtime` and the download of a missing runtime in
# `ztk bundle` (src/bundle/runtimes.zig) with a release on a local server:
# a key of the test signs a manifest of one runtime, and a build of ztk
# with the public key of the test installs it into the cache of a home
# folder of the test. It checks a good install, a changed file, a changed
# signature, and `ztk bundle` with no consent and with ZTK_RUNTIME_DOWNLOAD=1.
# The runtime of the release is the file RUNTIME (default: the runtime of
# the iOS Simulator of `zig build runtimes`, or a small file).
# Usage: tests/runtime-download.sh [RUNTIME]
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ztk-runtime.XXXXXX")
server=
trap 'if [ -n "$server" ]; then kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; fi; rm -rf "$tmp"' EXIT
fail=0
ok() { echo "ok $1"; }
bad() { echo "FAIL $1"; fail=1; }
version=$(sed -n 's/^ *\.version = "\(.*\)",$/\1/p' build.zig.zon | head -1)
target=aarch64-ios-simulator
src=${1:-zig-out/lib/ztk/runtime/$target/ztk}
[ -f "$src" ] || { src=$tmp/fake; printf 'a runtime of the test\n' > "$src"; }
# The key of the test, and a ztk with its public key.
keys=$(zig run tools/runtime-sign.zig -- keygen)
secret=$(echo "$keys" | sed -n 's/^secret key.*: //p')
public=$(echo "$keys" | sed -n 's/^public key.*: //p')
zig build -Druntime-key="$public" -p "$tmp/ztk" ${ZTK_FORK:+--fork="$ZTK_FORK"}
ztk=$tmp/ztk/bin/ztk
# The release: the runtime, its asset, and the signed manifest.
mkdir -p "$tmp/rt/$target" "$tmp/dist"
cp "$src" "$tmp/rt/$target/ztk"
gzip -9n -c "$tmp/rt/$target/ztk" > "$tmp/dist/ztk-runtime-$version-$target.gz"
ZTK_RUNTIME_SIGNING_KEY=$secret zig run tools/runtime-sign.zig -- sign "$version" "$tmp/rt" "$tmp/dist" > /dev/null
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$tmp/dist" > "$tmp/http.log" 2>&1 &
server=$!
n=0
until curl -s -o /dev/null "http://127.0.0.1:$port/"; do n=$((n + 1)); [ "$n" -lt 50 ] || { echo "no server"; exit 1; }; sleep 0.1; done
export ZTK_RUNTIME_URL="http://127.0.0.1:$port"
# The home folder of the test, so the cache of the user stays as it is.
fake_home=$tmp/user
export HOME="$fake_home" XDG_CACHE_HOME="$fake_home/.cache"
mkdir -p "$HOME"
# 1. install, path, and remove.
"$ztk" runtime install "$target" > "$tmp/out" 2>&1 && ok install || { bad install; cat "$tmp/out"; }
cached=$("$ztk" runtime path "$target")
cmp -s "$cached" "$src" && ok same-bytes || bad same-bytes
"$ztk" runtime list | grep -q "$target.*in the cache" && ok list || bad list
"$ztk" runtime remove "$target" > /dev/null && [ ! -f "$cached" ] && ok remove || bad remove
# 2. A changed asset: the SHA-256 refuses it.
cp "$tmp/dist/ztk-runtime-$version-$target.gz" "$tmp/good.gz"
gzip -dc "$tmp/good.gz" > "$tmp/changed"; printf 'X' >> "$tmp/changed"; gzip -9n -c "$tmp/changed" > "$tmp/dist/ztk-runtime-$version-$target.gz"
if "$ztk" runtime install "$target" > "$tmp/out" 2>&1; then bad changed-file; else grep -q "SHA-256" "$tmp/out" && ok changed-file || { bad changed-file; cat "$tmp/out"; }; fi
cp "$tmp/good.gz" "$tmp/dist/ztk-runtime-$version-$target.gz"
# 3. A changed manifest: the signature refuses it.
cp "$tmp/dist/ztk-runtimes-$version.json" "$tmp/good.json"
sed 's/"size":/"size": /' "$tmp/good.json" > "$tmp/dist/ztk-runtimes-$version.json"
if "$ztk" runtime install "$target" > "$tmp/out" 2>&1; then bad changed-manifest; else grep -q "signature" "$tmp/out" && ok changed-manifest || { bad changed-manifest; cat "$tmp/out"; }; fi
cp "$tmp/good.json" "$tmp/dist/ztk-runtimes-$version.json"
# 4. ztk bundle with a missing runtime and no terminal: no download, and
#    the message names the commands.
printf 'puts hi\n' > "$tmp/main.tcl"
if "$ztk" bundle -o "$tmp/App.app" --target "$target" "$tmp/main.tcl" < /dev/null > "$tmp/out" 2>&1; then bad no-consent; else
    grep -q "ztk runtime install $target" "$tmp/out" && [ ! -f "$cached" ] && ok no-consent || { bad no-consent; cat "$tmp/out"; }
fi
# 5. With ZTK_RUNTIME_DOWNLOAD=1 the runtime downloads, and the bundle
#    gets it (a fake runtime makes no app, so only the download counts).
ZTK_RUNTIME_DOWNLOAD=1 "$ztk" bundle -o "$tmp/App.app" --target "$target" "$tmp/main.tcl" < /dev/null > "$tmp/out" 2>&1 || true
grep -q "downloading the runtime of $target" "$tmp/out" && cmp -s "$cached" "$src" && ok consent || { bad consent; cat "$tmp/out"; }
[ "$fail" -eq 0 ] && echo "runtime-download.sh: passed"
exit "$fail"
