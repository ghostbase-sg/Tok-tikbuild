#!/bin/bash
# Render only the actual settings views. Does not read an IPA or require signing credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/build/Capture.app"
mkdir -p "$app" build/previews
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
export SDKROOT="$sdk"
arch="$(uname -m)"
target="$arch-apple-ios15.0-simulator"
id=sg.ghostbase.JerkTokCapture
# The CLI-built simulator target needs its own simulated application ID.
# These values never go into the iPhone library or a distribution profile.
cat > build/Capture.simulated.xcent <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>application-identifier</key><string>SIMULATOR0.$id</string>
<key>keychain-access-groups</key><array><string>SIMULATOR0.$id</string></array>
</dict></plist>
PLIST
plutil -lint build/Capture.simulated.xcent
xcrun --sdk iphonesimulator clang -isysroot "$sdk" -target "$target" -fobjc-arc -c Sources/iOS/Entry.m -o build/EntrySim.o
gtm="$PWD/build/gtm-test/Sources/Core"
test -f "$gtm/GTMSessionFetcher.m"
objects=()
for source in "$gtm"/*.m Tests/GoogleTransport.m; do
  object="build/$(basename "$source" .m).o"
  xcrun --sdk iphonesimulator clang -isysroot "$sdk" -target "$target" -fobjc-arc -fblocks \
    -DGTM_DISABLE_FETCHER_TEST_BLOCK=0 -I"$gtm/Public" -I"$gtm/Public/GTMSessionFetcher" -I"$gtm" \
    -c "$source" -o "$object"
  objects+=("$object")
done
cat > build/Simulator.h <<'HEADER'
#import "../Sources/iOS/JerkTok.h"
void JTCheckGoogleTransport(NSInteger code, BOOL match, BOOL transient, NSUInteger delay, void (^ _Nonnull done)(NSInteger));
HEADER
xcrun --sdk iphonesimulator swiftc -swift-version 5 -parse-as-library -sdk "$sdk" -target "$target" \
  -module-name JerkTok -Xcc -DJT_SWIFT=1 -import-objc-header build/Simulator.h \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker build/Capture.simulated.xcent \
  Sources/Core/*.swift Sources/iOS/*.swift Tests/Capture.swift build/EntrySim.o "${objects[@]}" \
  -framework SystemConfiguration -framework Security -framework CFNetwork -lz -o "$app/Capture"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Capture</string>
<key>CFBundleName</key><string>Capture</string>
<key>CFBundleIdentifier</key><string>sg.ghostbase.JerkTokCapture</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>5</string>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLSchemes</key><array><string>sg.ghostbase.jerktokcapture</string></array>
</dict></array>
<key>MinimumOSVersion</key><string>15.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
codesign --force --sign - "$app"
unset SDKROOT
xcrun simctl list runtimes
udid="$(xcrun simctl list devices available -j | python3 -c 'import json,sys
entries=json.load(sys.stdin)["devices"]
ios=sorted([k for k in entries if ".iOS-" in k],reverse=True)
print(next((d["udid"] for k in ios for d in entries[k] if d["name"].startswith("iPhone")), ""))')"
if test -z "$udid"; then
  udid="$(xcrun simctl create JerkTokCapture com.apple.CoreSimulator.SimDeviceType.iPhone-16)"
fi
echo "Testing $udid"
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" "$app"
root="$(xcrun simctl get_app_container "$udid" "$id" data)/Documents"
# The simulator and runner share loopback. Safari gets one fixed redirect to
# this test process only. No account, OAuth credentials or request logging.
port_file="$(mktemp)"
python3 - "$port_file" <<'PY' &
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import sys

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path != '/return':
            self.send_response(404)
        else:
            self.send_response(302)
            self.send_header('Location', 'sg.ghostbase.jerktokcapture://complete')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', '0')
        self.end_headers()

with HTTPServer(('127.0.0.1', 0), Handler) as server:
    Path(sys.argv[1]).write_text(str(server.server_port))
    server.serve_forever()
PY
loopback=$!
trap 'kill "$loopback" 2>/dev/null || true' EXIT
for n in {1..20}; do
  if test -s "$port_file"; then break; fi
  sleep 0.25
done
test -s "$port_file"
# Wait for scene activation before testing a stalled main queue. Keep only the
# test process's own console output, with no simulator-wide log collection.
xcrun simctl launch --stdout="$PWD/build/record.out" --stderr="$PWD/build/record.err" "$udid" "$id" --record --port "$(cat "$port_file")"
for n in {1..165}; do
  if test -f "$root/recorded.txt" || grep -qE 'Fatal error:|Precondition failed|Assertion failed' build/record.err; then break; fi
  sleep 1
done
if ! grep -q '^PASS' "$root/recorded.txt"; then
  tail -65 build/record.err
  exit 1
fi
if grep -q 'Unbalanced calls to begin/end appearance transitions' build/record.err; then
  echo "UIKit reported an unbalanced appearance transition"
  grep 'Unbalanced calls to begin/end appearance transitions' build/record.err | cut -c 1-300
  exit 1
fi
echo "PASS: system web session returned to the simulator app on loopback. Same-window alerts, Safari and WebKit stayed visible."
echo "PASS: GTMSessionFetcher 3.3.2 offline transport, UIKit, watchdog and recorder"
xcrun simctl terminate "$udid" "$id"
xcrun simctl launch --stdout="$PWD/build/recover.out" --stderr="$PWD/build/recover.err" "$udid" "$id" --recover
for n in {1..110}; do
  if grep -qE 'Fatal error:|Precondition failed|Assertion failed' build/recover.err; then break; fi
  if test -f "$root/result.txt"; then
    cat "$root/result.txt"
    echo
    grep -q '^PASS' "$root/result.txt"
    cp "$root"/*.png build/previews/
    exit 0
  fi
  sleep 1
done
echo "Simulator timed out"
tail -30 build/recover.err
exit 1
