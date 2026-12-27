#!/bin/sh
# Checks the native commands of a package in the runtime of an Android
# app (ztk#2582): examples/web-extension builds libztk.so with its
# commands, and an app bundled with that runtime writes their output to
# the log: demo::twice of Zig, demo::format of C code that calls snprintf
# of the NDK, and demo::folder, the folder of the app on the device,
# which the script names `/`. With -Dnone the package builds the same
# file as `zig build android` of ztk. It installs the app on the running
# emulator or device.
#
#   tests/android-extension.sh [ztk] [target]
#
# It needs the ztk program, the NDK in ANDROID_NDK_HOME, and adb on the
# PATH, or ADB. Both runtimes are ReleaseFast: a Debug build has the
# paths of the sources in its DWARF, and they differ between the folders.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk=${1:-$root/zig-out/bin/ztk}
# The script changes its folder, so the program gets its full path.
ztk="$(cd "$(dirname "$ztk")" && pwd)/$(basename "$ztk")"
target=${2:-x86_64-linux-android}
adb=${ADB:-adb}
zig=${ZIG:-zig}
id=org.ztk.extensiontest
[ -n "${ANDROID_NDK_HOME:-}" ] || { echo "SKIP: no ANDROID_NDK_HOME"; exit 77; }
work="$(mktemp -d)"
trap 'rm -rf "$work" "$root/examples/web-extension/zig-pkg" "$root/examples/web-extension/.zig-cache"' EXIT
rt=lib/ztk/runtime/$target/libztk.so

# The runtime of ztk, and that of the package with no extensions.
(cd "$root" && "$zig" build android -Dtarget="$target" -Doptimize=ReleaseFast --prefix "$work/ztk" --cache-dir "$work/cache")
cd "$root/examples/web-extension"
"$zig" build android -Dtarget="$target" -Doptimize=ReleaseFast -Dnone --prefix "$work/none" --cache-dir "$work/cache"
cmp "$work/ztk/$rt" "$work/none/$rt" || { echo "FAIL: the runtime with no extensions differs from zig build android"; exit 1; }
echo "ok: the runtime with no extensions is the same file as zig build android"

# The runtime with demo::twice, and an app that calls it.
"$zig" build android -Dtarget="$target" -Doptimize=ReleaseFast --prefix "$work/ext" --cache-dir "$work/cache"
mkdir -p "$work/app"
printf 'ttk::label .l -text [demo::twice 21]; pack .l\nputs "ztk-test: [demo::twice 21] [demo::format 21] [demo::folder] [file exists /main.tcl]"\n' > "$work/app/main.tcl"
(cd "$work/app" && "$ztk" bundle -o "$work/ExtensionTest.apk" --target "$target" --runner "$work/ext/$rt" --id $id main.tcl)
"$adb" uninstall $id > /dev/null 2>&1 || true
"$adb" install "$work/ExtensionTest.apk"
"$adb" logcat -c
"$adb" shell am start -W -n $id/android.app.NativeActivity > /dev/null
log() { "$adb" logcat -d -s ztk:I | tr -d '\r'; }
n=0
until log | grep -q 'ztk-test: '; do
    n=$((n + 1))
    [ $n -lt 40 ] || { echo "FAIL: no \"ztk-test:\" in the log"; log; exit 1; }
    sleep 0.5
done
# The folder: the files of the app on the device, where the script
# finds its main.tcl as /main.tcl.
line=$(log | sed -n 's/.*ztk-test: //p' | tail -1)
case "$line" in
"42 c42 /data/"*"/$id/"*"/app 1") ;;
*) echo "FAIL: got \"$line\", want \"42 c42 /data/.../$id/.../app 1\""; exit 1 ;;
esac
"$adb" uninstall $id > /dev/null 2>&1 || true
echo "ok: $target: the app of a runtime with the commands of the package wrote $line"
