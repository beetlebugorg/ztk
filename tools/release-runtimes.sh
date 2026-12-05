#!/bin/sh
# The runtimes of a release (src/bundle/runtimes.zig, `ztk runtime`).
#
#   tools/release-runtimes.sh build OUT TARGET...
#       builds the runtime of each target into OUT/TARGET/FILE: the
#       targets of Linux, macOS, and Windows with `zig build runtimes`,
#       of iOS too (on macOS, with Xcode), of Android with
#       `zig build android` (with ANDROID_NDK_HOME), and web: the folder
#       of the web build (ztk.wasm, ztk.js, webgpu.js, fonts/).
#   tools/release-runtimes.sh pack VERSION RUNTIMES DIST
#       writes DIST/ztk-runtime-VERSION-TARGET.gz for each runtime of
#       RUNTIMES (for web, of OUT/web/web.zip, a zip of the folder), and the manifest and its signature with
#       tools/runtime-sign.zig and the secret key of
#       ZTK_RUNTIME_SIGNING_KEY.
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
cmd=${1:?usage: release-runtimes.sh build OUT TARGET... | pack VERSION RUNTIMES DIST}
shift
case "$cmd" in
build)
    out=${1:?OUT}
    shift
    mkdir -p "$out"
    desk=
    for t in "$@"; do
        case "$t" in
        *-android)
            zig build android -Dtarget="$t" -Doptimize=ReleaseFast --prefix "$out/.android-$t"
            mkdir -p "$out/$t"
            cp "$out/.android-$t/lib/ztk/runtime/$t/libztk.so" "$out/$t/"
            rm -rf "$out/.android-$t"
            ;;
        *) desk="${desk:+$desk,}$t" ;;
        esac
    done
    if [ -n "$desk" ]; then
        zig build runtimes -Druntime-targets="$desk" --prefix "$out/.desk"
        cp -R "$out/.desk/lib/ztk/runtime/." "$out/"
        rm -rf "$out/.desk"
    fi
    ;;
pack)
    version=${1:?VERSION}
    rt=${2:?RUNTIMES}
    dist=${3:?DIST}
    mkdir -p "$dist"
    if ! ls -d "$rt"/*/ > /dev/null 2>&1; then
        echo "release-runtimes.sh: no runtime in $rt" >&2
        exit 1
    fi
    for d in "$rt"/*/; do
        t=$(basename "$d")
        # The folder of the web build is one zip (src/bundle/runtimes.zig).
        if [ -f "${d}ztk.wasm" ]; then
            rm -f "${d}web.zip"
            (cd "$d" && python3 -I -m zipfile -c ../.web.zip ztk.wasm ztk.js webgpu.js fonts)
            mv "$rt/.web.zip" "${d}web.zip"
        fi
        # The runtime of the folder: libztk.so, ztk.exe, ztk, or web.zip (a
        # folder of Windows also has ztk.pdb).
        f=
        for n in libztk.so ztk.exe ztk web.zip; do [ -f "$d$n" ] && { f=$n; break; }; done
        [ -n "$f" ] || { echo "release-runtimes.sh: no runtime in $d" >&2; exit 1; }
        # Each DLL that a runtime of Windows loads at its start is in
        # each Windows (ci/windows-imports.txt).
        if [ "$f" = ztk.exe ]; then python3 -I tools/pe-imports.py "$d$f"; fi
        gzip -9n -c "$d$f" > "$dist/ztk-runtime-$version-$t.gz"
    done
    zig run tools/runtime-sign.zig -- sign "$version" "$rt" "$dist"
    ;;
*)
    echo "release-runtimes.sh: bad command $cmd" >&2
    exit 2
    ;;
esac
