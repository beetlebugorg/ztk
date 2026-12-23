#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the architecture map (examples/archmap) on a small made-up program:
# build.tcl writes the data of a true description, and names each fault of a
# wrong one. Then tests/archmap.tcl clicks through the app in ztk --headless.
#
#   tests/archmap.sh [ztk]
set -eu
cd "$(dirname "$0")/.."
ztk=${1:-zig-out/bin/ztk}
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
mkdir -p "$dir/src/read"
cat > "$dir/src/read/read.zig" <<'Z'
const records = @import("records.zig");
/// Opens a file.
pub fn open() void {
    records.next();
}
test "open" {
    open();
}
Z
echo 'const a = 1;' > "$dir/src/alone.zig"
echo 'pub fn next() void {}' > "$dir/src/read/records.zig"
echo 'const read = @import("read");' > "$dir/src/draw.zig"
printf 'test "a" {}\ntest "b" {}\n' > "$dir/src/read/read_test.zig"
cat > "$dir/true.tcl" <<'T'
title "Toy" "A small program"
box read "Read" {
    says "Reads the file."
    code src/read/
    box open "Open" { says "Opens it."; code src/read/read.zig; show src/read/read.zig open }
    box records "Records" { says "Splits it."; code src/read/records.zig }
    arrow open records "bytes"
}
box draw "Draw" { says "Draws it."; code src/ }
arrow read draw "records"
T
build() { "$ztk" --headless --allow interp,file,channels examples/archmap/build.tcl "$1" "$dir" "$dir/map.dat" </dev/null 2>&1; }
fail() { echo "archmap: $1"; exit 1; }

out=$(build "$dir/true.tcl") || fail "a true description fails: $out"
[ "$out" = "archmap: 4 boxes, 4 files, 11 lines" ] || fail "the counts are wrong: $out"

# One fault in each description, and the text that names it.
wrong() {
    sed "$1" "$dir/true.tcl" > "$dir/wrong.tcl"
    if out=$(build "$dir/wrong.tcl"); then fail "the build takes: $1"; fi
    case $out in *"$2"*) ;; *) fail "no \"$2\" in: $out" ;; esac
}
wrong 's/show \(.*\) open/show \1 close/' "has no function or type close"
wrong 's/records\.zig/gone.zig/' "there is no src/read/gone.zig"
wrong 's/code src\/ /code src\/read\/read.zig /' "is in two boxes"
wrong 's/^arrow read draw.*/strict/' "draw uses read, and no arrow shows it"
wrong 's/^box draw.*/box far "Far" { says "Alone."; code src\/draw.z* }/; s/^arrow read draw.*/arrow read draw x/' 'names the box "draw", which is not there'
wrong 's/^arrow read draw.*/box alone "Alone" { says "Alone."; code src\/alone.zig }; arrow read alone x/' "has no proof"
wrong 's/^box draw.*/box draw "Draw" { code src\/ }/' "box draw: it says nothing"
wrong 's/^title.*/exec ls/' 'invalid command name "exec"'
mkdir "$dir/src/new" && echo 'const a = 1;' > "$dir/src/new/a.zig"
wrong 's/code src\/ /code src\/draw.zig src\/alone.zig /' "src/new/a.zig is in no box"

grep -q 'tests 3' "$dir/map.dat" || fail "the tests of read_test.zig do not count"

"$ztk" --headless --allow file,channels,clock,event examples/archmap/main.tcl \
    -data "$dir/map.dat" -test tests/archmap.tcl </dev/null
echo "archmap: ok"
