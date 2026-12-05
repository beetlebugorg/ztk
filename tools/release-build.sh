#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Builds the release archives of ztk into a folder.
# Use: tools/release-build.sh <version> <dist folder> [target ...]
# The version is the tag with no v (0.1.0-alpha). With no target, the
# script builds each target of the release, one after the other. The
# release workflow gives one target to each job.
#
# Each program is built with its symbols. The script writes the symbols
# of each target to a file of their own (NAME.symbols.tar.gz), then
# strips the program of the archive, so the download of a user has no
# symbols and a crash report still decodes: tools/crash-decode.py reads
# the symbol file of the release. The strip keeps each byte of the code,
# so the addresses of a report fit the symbol file. A build with
# -Dstrip=true has other code, and its addresses fit no symbol file.
#
# The script needs llvm-nm and llvm-strip (LLVM_NM and LLVM_STRIP name
# them, or the PATH has them, also with a version suffix such as
# llvm-strip-18). The program of Windows has its symbols in ztk.pdb,
# which the build writes next to it, and is not stripped.
set -eu
version=${1:?usage: release-build.sh <version> <dist> [target ...]}
dist=${2:?usage: release-build.sh <version> <dist> [target ...]}
shift 2
targets=${*:-x86_64-linux-musl aarch64-linux-musl x86_64-macos aarch64-macos x86_64-windows}
cd "$(dirname "$0")/.."

if [ ! -f build.zig ]; then
    echo "error: the repository has no build.zig" >&2
    exit 1
fi
if ! grep -q "\.version = \"$version\"" build.zig.zon; then
    echo "error: the version in build.zig.zon is not $version" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$dist"
options=$(zig build -h)

# Prints the build flags for a target, if the build has the options.
# Each program has the full GUI backend of its platform, the default of
# the build: Wayland, X11, the direct backend, and Vulkan on Linux, and
# AppKit and Metal on macOS.
flags() {
    case "$1" in
        *linux*) backends=wayland,direct,headless ;;
        *macos*) backends=appkit,headless ;;
        *) backends=headless ;;
    esac
    case "$options" in *-Dbackends*) printf ' -Dbackends=%s' "$backends" ;; esac
    # With symbols: the script strips the program after it saved them.
    case "$options" in *-Dstrip*) printf ' -Dstrip=false' ;; esac
}

# Finds an LLVM tool: the variable, the name, or the name with a version.
tool() {
    if [ -n "$2" ]; then echo "$2"; return; fi
    if command -v "$1" >/dev/null 2>&1; then command -v "$1"; return; fi
    for f in /usr/bin/"$1"-* /usr/lib/llvm-*/bin/"$1" /opt/homebrew/opt/llvm*/bin/"$1" /usr/local/opt/llvm*/bin/"$1"; do
        if [ -x "$f" ]; then last=$f; fi
    done
    if [ -n "${last:-}" ]; then echo "$last"; return; fi
    echo "error: $1 is not on this machine. Install LLVM, or name the tool in a variable." >&2
    exit 1
}
last=
nm=$(tool llvm-nm "${LLVM_NM:-}")
last=
strip=$(tool llvm-strip "${LLVM_STRIP:-}")

ztcl_dir=$(ls -d zig-pkg/ztcl-* 2>/dev/null | head -n 1)
if [ -z "$ztcl_dir" ] || [ ! -f "$ztcl_dir/LICENSE" ]; then
    echo "error: the ztcl package has no LICENSE in zig-pkg" >&2
    exit 1
fi

# The commit that `ztk version` prints.
commit=$(git rev-parse --short=7 HEAD 2>/dev/null || true)

# The web build, the same in each archive: web/ next to the program has
# what `ztk bundle --target wasm` and `--target web` need with no
# --runner (ztk#1329): ztk.wasm, ztk.js, webgpu.js, and fonts/.
zig build wasm --prefix "$work/wasm"
web="$work/web"
mkdir -p "$web/fonts"
cp "$work/wasm/web/ztk.wasm" "$work/wasm/web/ztk.js" "$work/wasm/web/webgpu.js" "$web/"
cp "$work/wasm/web/fonts/"* "$web/fonts/"

for t in $targets; do
    # shellcheck disable=SC2046
    zig build -Dtarget="$t" -Doptimize=ReleaseFast -Dcommit="$commit" --prefix "$work/out/$t" $(flags "$t")
    name="ztk-$version-$t"
    pkg="$work/pkg/$name"
    mkdir -p "$pkg/licenses/ztcl"
    cp LICENSE README.md "$pkg/"
    cp "$ztcl_dir/LICENSE" "$pkg/licenses/ztcl/"
    if [ -d "$ztcl_dir/licenses" ]; then
        cp "$ztcl_dir"/licenses/* "$pkg/licenses/ztcl/"
    fi
    if [ -d licenses ]; then
        cp -r licenses/. "$pkg/licenses/"
    fi
    if [ -d assets/fonts ]; then
        find assets/fonts -name 'LICENSE*' -exec cp {} "$pkg/licenses/" \;
    fi
    cp -r "$web" "$pkg/web"
    # The symbols of the target: a text file with one line for each
    # symbol (the address, the type, the name, by address), or the .pdb
    # of Windows.
    sym="$work/sym/$name.symbols"
    mkdir -p "$sym"
    case "$t" in
        *windows*)
            # Each DLL that loads at the start is in each Windows.
            python3 -I tools/pe-imports.py "$work/out/$t/bin/ztk.exe"
            cp "$work/out/$t/bin/ztk.exe" "$pkg/"
            if [ -f "$work/out/$t/bin/ztk.pdb" ]; then
                cp "$work/out/$t/bin/ztk.pdb" "$sym/"
            fi
            abs=$(cd "$dist" && pwd)
            (cd "$work/pkg" && zip -qr "$abs/$name.zip" "$name")
            ;;
        *)
            cp "$work/out/$t/bin/ztk" "$pkg/"
            {
                echo "# ztk $version $t"
                "$nm" -n --defined-only "$pkg/ztk"
            } > "$sym/ztk.sym"
            before=$(cksum < "$pkg/ztk")
            "$strip" --strip-all "$pkg/ztk"
            if [ "$before" = "$(cksum < "$pkg/ztk")" ]; then
                echo "error: llvm-strip did not change the program of $t" >&2
                exit 1
            fi
            if [ "$(grep -c ' [tT] ' "$sym/ztk.sym")" -lt 1000 ]; then
                echo "error: the program of $t has no symbols to save" >&2
                exit 1
            fi
            tar -C "$work/pkg" -czf "$dist/$name.tar.gz" "$name"
            ;;
    esac
    if [ -n "$(ls "$sym")" ]; then
        tar -C "$work/sym" -czf "$dist/$name.symbols.tar.gz" "$name.symbols"
    fi
done
