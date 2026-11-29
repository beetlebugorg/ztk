#!/bin/sh
# Builds the ztk program for the iOS Simulator, puts it in an app with
# tests/ios/main.tcl, installs the app in a simulator, starts it, taps
# its button three times through ZTK_TEST_TAPS, and saves a screenshot.
# It needs Xcode.
# Usage: tests/ios-sim.sh [screenshot.png] [simulator name]
# SPDX-License-Identifier: BSD-2-Clause
set -eu
: "${DEVELOPER_DIR:=/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR
shot=${1:-zig-out/ios-sim.png}
case "$(uname -m)" in
arm64) target=aarch64-ios-simulator ;;
*) target=x86_64-ios-simulator ;;
esac
zig build -Dtarget="$target" ${ZTK_FORK:+--fork="$ZTK_FORK"} --prefix zig-out/ios-sim
app=zig-out/ios-sim/ZtkTest.app
rm -rf "$app"
mkdir -p "$app"
cp zig-out/ios-sim/bin/ztk "$app/ztk"
cp tests/ios/main.tcl "$app/main.tcl"
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>ztk</string>
  <key>CFBundleIdentifier</key><string>org.ztk.test</string>
  <key>CFBundleName</key><string>ZtkTest</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>MinimumOSVersion</key><string>18.0</string>
  <key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
  <key>UILaunchScreen</key><dict/>
  <key>UIApplicationSceneManifest</key>
  <dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict>
</plist>
PLIST
codesign -s - -f "$app" >/dev/null
name=${2:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$name (" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-sim.sh: no simulator \"$name\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
log=zig-out/ios-sim/console.txt
SIMCTL_CHILD_ZTK_TEST_TAPS="200,330 200,330 200,330" xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.test >"$log" 2>&1 &
pid=$!
n=0
until grep -q "ztk-ios: ready" "$log" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 60 ]; then
        echo "ios-sim.sh: the app did not start; its output:" >&2
        cat "$log" >&2
        kill "$pid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
# Three taps on the button of the app (ZTK_TEST_TAPS of the UIKit
# backend) raise the count to 3.
n=0
until grep -q "ztk-ios: count 3" "$log" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 20 ]; then
        echo "ios-sim.sh: the taps did not reach the button; the output:" >&2
        cat "$log" >&2
        kill "$pid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
sleep 1
xcrun simctl io "$udid" screenshot "$shot" >/dev/null
grep "ztk-ios:" "$log"
xcrun simctl terminate "$udid" org.ztk.test || true
kill "$pid" 2>/dev/null || true
echo "simulator: $name ($udid), screenshot: $shot"
