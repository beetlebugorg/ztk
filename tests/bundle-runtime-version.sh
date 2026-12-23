#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# `ztk bundle` and a runtime of another build in lib/ztk/runtime/TARGET,
# beside the program: it must not get into an app.
# Use: tests/bundle-runtime-version.sh [ztk]
# Exit status: 0 passed, 1 failed, 77 when ztk is not built.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
cp "$ztk" "$tmp/bin/ztk"
echo 'puts "it runs"; exit' > "$tmp/app.tcl"
fail=0
bad() { echo "FAIL: $*"; sed 's/^/    /' "$tmp/log"; fail=1; }
# The target of this computer, from the message of a wrong one, is not
# there, so it comes from uname.
arch=$(uname -m); [ "$arch" = arm64 ] && arch=aarch64
case "$(uname -s)" in Linux) os=linux other=windows file=ztk.exe;; Darwin) os=macos other=linux file=ztk;; *) echo "SKIP: Linux and macOS only"; exit 77;; esac
here="$tmp/lib/ztk/runtime/$arch-$os" there="$tmp/lib/ztk/runtime/x86_64-$other"
mkdir -p "$here" "$there"
# mark FROM TO WHAT: a copy of a program with another mark of the same length.
mark() {
    python3 -I - "$1" "$2" "$3" <<'PY'
import re, sys
data = open(sys.argv[1], "rb").read()
marks = list(re.finditer(rb"ztk-build-mark:([^|\n\0]+)\|([^|\n\0]*)\|([^|\n\0]+)\n", data))
if len(marks) != 1: sys.exit("the program has %d marks" % len(marks))
m = marks[0]
if sys.argv[3] == "none": new = b"x" * len(m.group(0))
elif sys.argv[3] == "ztcl": new = m.group(0)[:-2] + b"~\n"
else: new = m.group(0).replace(m.group(1), b"0" * len(m.group(1)), 1)
open(sys.argv[2], "wb").write(data[:m.start()] + new + data[m.end():])
PY
}
version=$("$ztk" version | cut -d' ' -f2)
bundle() { rm -f "$tmp/app"*.out; ZTK_RUNTIME_DOWNLOAD=0 XDG_CACHE_HOME="$tmp/cache" HOME="$tmp" "$tmp/bin/ztk" bundle --offline -o "$tmp/app.out" "$@" "$tmp/app.tcl" > "$tmp/log" 2>&1; }
marked() { python3 -I -c 'import re, sys; print(re.search(rb"ztk-build-mark:([^|\n\0]+)\|", open(sys.argv[1], "rb").read()).group(1).decode())' "$tmp/app.out"; }

for what in version ztcl none; do
    mark "$ztk" "$here/ztk" $what || exit 1
    chmod +x "$here/ztk"
    if bundle --target "$arch-$os"; then
        [ "$(marked)" = "$version" ] || bad "an app with the engine of another build ($what)"
        [ "$(grep -c "is ztk.*and this ztk is ztk $version\|of an older ztk" "$tmp/log")" = 1 ] || bad "one message names the runtime ($what)"
    else bad "bundle for this computer ($what)"; fi
    cp "$here/ztk" "$there/$file"
    bundle --target "x86_64-$other" && bad "an app for x86_64-$other with another build ($what)"
    grep -q "It is not used" "$tmp/log" || bad "the message for x86_64-$other ($what)"
    [ ! -e "$tmp/app.out" ] || bad "a file is left ($what)"
done
# The same build goes in with no message, and a chosen runtime with no check.
cp "$ztk" "$here/ztk"
bundle --target "$arch-$os" || bad "the same build"
grep -q 'the runtime' "$tmp/log" && bad "a message for the same build"
mark "$ztk" "$tmp/chosen" version
bundle --target "$arch-$os" --runner "$tmp/chosen" || bad "--runner"
grep -q 'the runtime' "$tmp/log" && bad "a message for --runner"
[ "$fail" = 0 ] && echo "ok: bundle-runtime-version"
exit $fail
