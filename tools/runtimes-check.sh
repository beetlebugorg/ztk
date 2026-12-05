#!/bin/sh
# Checks the runtimes of a release before the release: the folder
# RUNTIMES of `tools/release-runtimes.sh build` gets its assets and a
# manifest signed with a new key of the check (never the key of the
# release), a build of ztk with the public key of the check serves as the
# user, and `ztk runtime install` must install each runtime of RUNTIMES
# from a local server with the same bytes. So the names of the assets,
# the manifest, the signature, and the version are the ones that
# `ztk runtime` asks for, for each target (src/bundle/runtimes.zig).
# The job runtimes-check of release.yml runs it in a dry run.
# Usage: tools/runtimes-check.sh RUNTIMES
# SPDX-License-Identifier: BSD-2-Clause
set -eu
rt=$(cd "${1:?usage: runtimes-check.sh RUNTIMES}" && pwd)
cd "$(dirname "$0")/.."
version=$(sed -n 's/^ *\.version = "\(.*\)",$/\1/p' build.zig.zon | head -1)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ztk-runtimes-check.XXXXXX")
server=
trap 'if [ -n "$server" ]; then kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; fi; rm -rf "$tmp"' EXIT
keys=$(zig run tools/runtime-sign.zig -- keygen)
secret=$(echo "$keys" | sed -n 's/^secret key.*: //p')
public=$(echo "$keys" | sed -n 's/^public key.*: //p')
ZTK_RUNTIME_SIGNING_KEY=$secret tools/release-runtimes.sh pack "$version" "$rt" "$tmp/dist"
# The ztk of the user: the headless backend is enough for `ztk runtime`.
zig build -Dbackends=headless -Dvulkan=false -Druntime-key="$public" -p "$tmp/ztk"
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$tmp/dist" > "$tmp/http.log" 2>&1 &
server=$!
n=0
until curl -s -o /dev/null "http://127.0.0.1:$port/"; do n=$((n + 1)); [ "$n" -lt 50 ] || { echo "no server"; exit 1; }; sleep 0.1; done
user=$tmp/user
mkdir -p "$user"
fail=0 count=0
for d in "$rt"/*/; do
    t=$(basename "$d")
    f=
    for n in libztk.so ztk.exe ztk ztk.wasm; do [ -f "$d$n" ] && { f=$n; break; }; done
    [ -n "$f" ] || { echo "FAIL $t: no runtime in $d"; fail=1; continue; }
    count=$((count + 1))
    if ! HOME="$user" XDG_CACHE_HOME="$user/.cache" LOCALAPPDATA="$user" ZTK_RUNTIME_URL="http://127.0.0.1:$port" \
        "$tmp/ztk/bin/ztk" runtime install "$t" --yes > "$tmp/out" 2>&1; then
        echo "FAIL $t: install"; cat "$tmp/out"; fail=1; continue
    fi
    # The file of the cache, from the line "TARGET: installed PATH". Not
    # `ztk runtime path`: for the target of this computer it gives the
    # running ztk.
    got=$(sed -n "s/^$t: installed //p" "$tmp/out")
    if [ "$(basename "$got")" != "$f" ] || ! cmp -s "$got" "$d$f"; then
        echo "FAIL $t: the installed file $got is not $d$f"; fail=1; continue
    fi
    # The web runtime is a folder: ztk.js comes with ztk.wasm.
    if [ "$f" = ztk.wasm ] && ! cmp -s "$(dirname "$got")/ztk.js" "${d}ztk.js"; then
        echo "FAIL $t: no ztk.js next to $got"; fail=1; continue
    fi
    echo "ok $t $f $(wc -c < "$d$f" | tr -d ' ') bytes"
done
[ "$count" -gt 0 ] || { echo "runtimes-check.sh: no runtime in $rt"; exit 1; }
[ "$fail" -eq 0 ] && echo "runtimes-check.sh: $count runtimes of ztk $version install with their names, signature, and SHA-256"
exit "$fail"
