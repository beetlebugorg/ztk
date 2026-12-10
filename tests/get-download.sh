#!/bin/sh
# Tests `ztk get` (src/bundle/getcmd.zig, ztk#1871) with a release of a
# package on a local server: a key of the test signs the manifest of two
# versions of the package `chromium`, and a build of ztk with the public
# key of the test installs them into the cache of a home folder of the
# test. It checks an install of a version, `list`, `path`, a second
# version, a changed zip, a changed signature, and `remove`.
# Usage: tests/get-download.sh      (ZTK_FORK=DIR builds with a checkout of ztcl)
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ztk-get.XXXXXX")
server=
trap 'if [ -n "$server" ]; then kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; fi; rm -rf "$tmp"' EXIT
fail=0
ok() { echo "ok $1"; }
bad() { echo "FAIL $1"; fail=1; }
case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) target=x86_64-linux ;; Linux-aarch64) target=aarch64-linux ;;
    Darwin-x86_64) target=x86_64-macos ;; Darwin-arm64) target=aarch64-macos ;;
    *) target=x86_64-windows ;;
esac
keys=$(zig run tools/runtime-sign.zig -- keygen)
secret=$(echo "$keys" | sed -n 's/^secret key.*: //p')
public=$(echo "$keys" | sed -n 's/^public key.*: //p')
zig build -Druntime-key="$public" -p "$tmp/ztk" ${ZTK_FORK:+--fork="$ZTK_FORK"}
ztk=$tmp/ztk/bin/ztk
# The releases v1.0.0 and v1.1.0: a zip of a folder with package.json.
for v in 1.0.0 1.1.0; do
    mkdir -p "$tmp/pkg-$v/$target" "$tmp/dist/v$v"
    python3 -I -c 'import sys, zipfile
z = zipfile.ZipFile(sys.argv[1], "w")
z.writestr("package.json", "{\"name\":\"chromium\",\"version\":\"%s\",\"executables\":[\"bin/run\"]}\n" % sys.argv[2])
z.writestr("bin/run", "#!/bin/sh\necho run\n")
z.writestr("lib/engine.txt", "the engine of the test\n")
z.close()' "$tmp/pkg-$v/$target/package.zip" "$v"
    gzip -9n -c "$tmp/pkg-$v/$target/package.zip" > "$tmp/dist/v$v/ztk-runtime-$v-$target.gz"
    ZTK_RUNTIME_SIGNING_KEY=$secret zig run tools/runtime-sign.zig -- sign-package "$v" "$tmp/pkg-$v" "$tmp/dist/v$v" > /dev/null
done
port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 -I -m http.server "$port" --bind 127.0.0.1 --directory "$tmp/dist" > "$tmp/http.log" 2>&1 &
server=$!
n=0
until curl -s -o /dev/null "http://127.0.0.1:$port/"; do n=$((n + 1)); [ "$n" -lt 50 ] || { echo "no server"; exit 1; }; sleep 0.1; done
fake_home=$tmp/user
export HOME="$fake_home" XDG_CACHE_HOME="$fake_home/.cache"
mkdir -p "$HOME"
# 1. Install v1.0.0, then list and path.
ZTK_PACKAGE_URL="http://127.0.0.1:$port/v1.0.0" "$ztk" get chromium@1.0.0 > "$tmp/out" 2>&1 && ok install || { bad install; cat "$tmp/out"; }
dir=$("$ztk" get path chromium)
grep -q '"version":"1.0.0"' "$dir/package.json" && [ -f "$dir/lib/engine.txt" ] && ok folder || bad folder
[ -x "$dir/bin/run" ] && [ ! -x "$dir/lib/engine.txt" ] && ok executables || bad executables
"$ztk" get list | grep -q "1.0.0" && ok list || bad list
# 2. A second install of the same version needs no network.
"$ztk" get chromium@1.0.0 | grep -q installed && ok again || bad again
# 3. v1.1.0: path gives the newest version.
ZTK_PACKAGE_URL="http://127.0.0.1:$port/v1.1.0" "$ztk" get chromium@v1.1.0 > "$tmp/out" 2>&1 && ok second || { bad second; cat "$tmp/out"; }
case "$("$ztk" get path chromium)" in */1.1.0/$target) ok newest ;; *) bad newest ;; esac
# 4. A changed zip: the SHA-256 refuses it, and no folder stays.
gz=$tmp/dist/v1.0.0/ztk-runtime-1.0.0-$target.gz
cp "$gz" "$tmp/good.gz"; printf 'X' >> "$tmp/pkg-1.0.0/$target/package.zip"; gzip -9n -c "$tmp/pkg-1.0.0/$target/package.zip" > "$gz"
"$ztk" get remove chromium@1.0.0 > /dev/null
if ZTK_PACKAGE_URL="http://127.0.0.1:$port/v1.0.0" "$ztk" get chromium@1.0.0 > "$tmp/out" 2>&1; then bad changed-file; else grep -q "SHA-256" "$tmp/out" && ok changed-file || { bad changed-file; cat "$tmp/out"; }; fi
[ ! -d "$XDG_CACHE_HOME/ztk/packages/chromium/1.0.0/$target" ] && ok no-folder || bad no-folder
cp "$tmp/good.gz" "$gz"
# 5. A changed manifest: the signature refuses it.
printf ' ' >> "$tmp/dist/v1.0.0/ztk-runtimes-1.0.0.json"
if ZTK_PACKAGE_URL="http://127.0.0.1:$port/v1.0.0" "$ztk" get chromium@1.0.0 > "$tmp/out" 2>&1; then bad changed-manifest; else grep -q "signature" "$tmp/out" && ok changed-manifest || { bad changed-manifest; cat "$tmp/out"; }; fi
# 6. remove: each version.
"$ztk" get remove chromium > /dev/null && ! "$ztk" get path chromium > /dev/null 2>&1 && ok remove || bad remove
exit $fail
