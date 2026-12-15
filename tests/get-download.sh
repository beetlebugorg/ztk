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
# 7. ztk::get from a script (ztk#1900): the install in a thread, with
# the event loop running, and the grant chromium.
cat > "$tmp/get.tcl" <<'TCL'
set ticks 0
proc tick {} {incr ::ticks; after 10 tick}
tick
set dir [ztk::get chromium@1.1.0]
puts "folder [file exists $dir/package.json] [expr {$ticks > 0}]"
# Version 1.0.0 is not in the folder of v1.1.0: the error comes to -command.
ztk::get chromium@1.0.0 -command {lappend ::got}
vwait ::got
puts "command [lindex $::got 0] [expr {[lindex $::got 1] ne ""}]"
puts "unknown [catch {ztk::get nope} m o] [dict get $o -errorcode]"
exit
TCL
ZTK_PACKAGE_URL="http://127.0.0.1:$port/v1.1.0" timeout 120 "$ztk" --headless --clock real --allow chromium "$tmp/get.tcl" > "$tmp/out" 2>&1 || true
grep -q '^folder 1 1$' "$tmp/out" && ok script-get || { bad script-get; cat "$tmp/out"; }
grep -q '^command error 1$' "$tmp/out" && ok script-error || { bad script-error; cat "$tmp/out"; }
grep -q '^unknown 1 ZTK GET UNKNOWN$' "$tmp/out" && ok script-unknown || bad script-unknown
printf 'puts [catch {ztk::get chromium} m o][dict get $o -errorcode]\nexit\n' > "$tmp/grant.tcl"
"$ztk" --headless "$tmp/grant.tcl" 2>&1 | grep -q '^1ZTK GET GRANT$' && ok script-grant || bad script-grant
# 8. The offer of the codecs, with no grant (ztk#1900).
timeout 60 "$ztk" --headless --clock real --allow webview tests/codecs-offer.tcl > "$tmp/out" 2>&1 || true
grep -q '^codecs offer: [0-9]* pass, 0 fail$' "$tmp/out" && ok codecs-offer || { bad codecs-offer; cat "$tmp/out"; }
# 9. The offer of the engine on first use (ztk#1871): no package, a
# yes, and the download from the local release.
"$ztk" get remove chromium > /dev/null 2>&1 || true
cat > "$tmp/engine.tcl" <<'TCL'
ztk::webview .w -engine chromium
puts "reason [string match "*not installed*" [.w engine -reason]]"
set ::ztk::priv::codecs::spec(chromium) chromium@1.1.0
rename tk_messageBox real_messageBox
proc tk_messageBox {args} {lappend ::boxes [dict get $args -message]; return [real_messageBox {*}$args]}
ztk::inject . dialog yes
puts "offer [ztk::webview::offerEngine .w]"
ztk::inject . dialog ok
vwait ::boxes
after 300 {set ::t 1}; vwait ::t
puts "end [lindex $::boxes end]"
puts "again [ztk::webview::offerEngine .w]"
puts "badarg [catch {ztk::webview::offerEngine .w -foo 1}]"
exit
TCL
env -u CI ZTK_WEBVIEW_ENGINE=1 ZTK_PACKAGE_URL="http://127.0.0.1:$port/v1.1.0" timeout 120 "$ztk" --headless --clock real --allow chromium,webview "$tmp/engine.tcl" > "$tmp/out" 2>&1 || true
grep -q '^reason 1$' "$tmp/out" && grep -q '^offer asked$' "$tmp/out" && grep -q '^end The download is complete.$' "$tmp/out" && grep -q '^again skipped$' "$tmp/out" && grep -q '^badarg 1$' "$tmp/out" && ok engine-offer || { bad engine-offer; cat "$tmp/out"; }
"$ztk" get path chromium > /dev/null 2>&1 && ok engine-installed || bad engine-installed
# With -ask 0 the app gave the consent: no question, then the download.
"$ztk" get remove chromium > /dev/null 2>&1 || true
cat > "$tmp/consent.tcl" <<'TCL'
ztk::webview .w -engine chromium
set ::ztk::priv::codecs::spec(chromium) chromium@1.1.0
rename tk_messageBox real_messageBox
proc tk_messageBox {args} {lappend ::boxes [dict get $args -message]; return ok}
puts "offer [ztk::webview::offerEngine .w -ask 0]"
vwait ::boxes
puts "boxes [llength $::boxes] [lindex $::boxes 0]"
exit
TCL
env -u CI ZTK_WEBVIEW_ENGINE=1 ZTK_PACKAGE_URL="http://127.0.0.1:$port/v1.1.0" timeout 120 "$ztk" --headless --clock real --allow chromium,webview "$tmp/consent.tcl" > "$tmp/out" 2>&1 || true
grep -q '^boxes 1 The download is complete.$' "$tmp/out" && "$ztk" get path chromium > /dev/null 2>&1 && ok engine-consent || { bad engine-consent; cat "$tmp/out"; }
# 10. The check of the offer of the codecs (ztk#1900): a release with
# this target shows the dialog, and a release with no entry for it shows
# nothing. The spec gives the version, as the release has no list.
other=x86_64-windows
[ "$target" = "$other" ] && other=aarch64-linux
mkdir -p "$tmp/pkg-1.2.0/$other" "$tmp/dist/v1.2.0"
cp "$tmp/pkg-1.1.0/$target/package.zip" "$tmp/pkg-1.2.0/$other/package.zip"
cp "$tmp/dist/v1.1.0/ztk-runtime-1.1.0-$target.gz" "$tmp/dist/v1.2.0/ztk-runtime-1.2.0-$other.gz"
ZTK_RUNTIME_SIGNING_KEY=$secret zig run tools/runtime-sign.zig -- sign-package 1.2.0 "$tmp/pkg-1.2.0" "$tmp/dist/v1.2.0" > /dev/null
for c in found:1.1.0 missing:1.2.0; do
    env -u CI ZTK_PACKAGE_URL="http://127.0.0.1:$port/v${c#*:}" timeout 60 "$ztk" --headless --clock real --allow chromium,webview tests/codecs-offer-check.tcl "${c%%:*}" "chromium-codecs@${c#*:}" > "$tmp/out" 2>&1 || true
    if [ "${c%%:*}" = found ]; then
        grep -q '^result checking$' "$tmp/out" && grep -q '^boxes 1$' "$tmp/out" && grep -q '^again skipped$' "$tmp/out" && ok codecs-check-found || { bad codecs-check-found; cat "$tmp/out"; }
    else
        grep -q '^result checking$' "$tmp/out" && grep -q '^boxes 0$' "$tmp/out" && grep -q '^again skipped$' "$tmp/out" && ok codecs-check-missing || { bad codecs-check-missing; cat "$tmp/out"; }
    fi
done
exit $fail
