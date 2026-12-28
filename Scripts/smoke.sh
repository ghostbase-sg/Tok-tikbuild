#!/bin/bash
# Render only the actual settings views. Does not read an IPA or require signing credentials.
set -euo pipefail
trap 'echo "Simulator check stopped at line $LINENO" >&2' ERR
cd "$(dirname "$0")/.."
app="$PWD/build/Capture.app"
mkdir -p build/previews
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
export SDKROOT="$sdk"
arch="$(uname -m)"
target="$arch-apple-ios15.0-simulator"
id=sg.ghostbase.JerkTokCapture
xcrun --sdk iphonesimulator clang -isysroot "$sdk" -target "$target" -fobjc-arc -c Sources/iOS/Entry.m -o build/EntrySim.o
gtm="$PWD/build/gtm-test/Sources/Core"
test -f "$gtm/GTMSessionFetcher.m"
oid="$PWD/build/appauth-test/Sources"
core="$oid/AppAuthCore"
ios="$oid/AppAuth/iOS"
test -f "$core/OIDAuthorizationService.m"
objects=()
for source in "$gtm"/*.m "$core"/*.m "$ios/OIDExternalUserAgentIOS.m" Tests/GoogleTransport.m; do
  object="build/$(basename "$source" .m).o"
  xcrun --sdk iphonesimulator clang -isysroot "$sdk" -target "$target" -fobjc-arc -fblocks \
    -DGTM_DISABLE_FETCHER_TEST_BLOCK=0 -I"$gtm/Public" -I"$gtm/Public/GTMSessionFetcher" -I"$gtm" \
    -I"$core" -I"$ios" -I"$oid" \
    -c "$source" -o "$object"
  objects+=("$object")
done
cat > build/Simulator.h <<'HEADER'
#import "../Sources/iOS/JerkTok.h"
void JTCheckGoogleTransport(NSInteger code, BOOL match, BOOL transient, NSUInteger delay, void (^ _Nonnull done)(NSInteger));
void JTCheckAppAuth(UIViewController * _Nonnull source, NSURL * _Nonnull local, void (^ _Nonnull done)(BOOL));
HEADER
# Two installations of our own simulator executable share a callback scheme.
# Only their bundle IDs and matching test entitlements differ.
build_simulator_copy() {
  local id="$1" app="$2" entitlements="$PWD/build/$1.simulated.xcent"
  mkdir -p "$app"
  # The CLI-built simulator target needs its own simulated application ID.
  # These values never go into the iPhone library or a distribution profile.
  cat > "$entitlements" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>application-identifier</key><string>SIMULATOR0.$id</string>
<key>keychain-access-groups</key><array><string>SIMULATOR0.$id</string></array>
</dict></plist>
PLIST
  plutil -lint "$entitlements"
  xcrun --sdk iphonesimulator swiftc -swift-version 5 -parse-as-library -sdk "$sdk" -target "$target" \
    -module-name JerkTok -Xcc -DJT_SWIFT=1 -import-objc-header build/Simulator.h \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker "$entitlements" \
    Sources/Core/*.swift Sources/iOS/*.swift Tests/Capture.swift build/EntrySim.o "${objects[@]}" \
    -framework SystemConfiguration -framework Security -framework CFNetwork -framework SafariServices \
    -framework AuthenticationServices -lz -o "$app/Capture"
  cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Capture</string>
<key>CFBundleName</key><string>Capture</string>
<key>CFBundleIdentifier</key><string>$id</string>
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
}
peer_id=sg.ghostbase.JerkTokCapturePeer
peer_app="$PWD/build/CapturePeer.app"
build_simulator_copy "$id" "$app"
build_simulator_copy "$peer_id" "$peer_app"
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
echo "Installing both simulator copies"
xcrun simctl install "$udid" "$app"
xcrun simctl install "$udid" "$peer_app"
peer_root="$(xcrun simctl get_app_container "$udid" "$peer_id" data)/Documents"
root="$(xcrun simctl get_app_container "$udid" "$id" data)/Documents"
# Start a loopback-only server before launching a session. No account,
# OAuth credentials or request logging. No hostname lookup at startup.
echo "Starting the local web-session return endpoint"
port_file="$PWD/build/loopback.port"
: > "$port_file"
python3 - "$port_file" "$peer_root" "$root" <<'PY' &
from http.server import BaseHTTPRequestHandler
from socketserver import ThreadingTCPServer
from pathlib import Path
from urllib.parse import parse_qs, urlencode, urlsplit
from time import time
import sys

# Only the two test containers installed in this job. The marker contains
# a timestamp, never a URL, query or authorization result.
containers = {'peer':Path(sys.argv[2]), 'first':Path(sys.argv[3])}
redirects = {'/return/'+copy:folder/'redirect-time' for copy,folder in containers.items()}
denials = {'/appauth/'+copy:folder/'appauth-redirect-time' for copy,folder in containers.items()}
for directory in containers.values():
    if directory.name != 'Documents' or not directory.parent.is_dir():
        raise RuntimeError('Missing simulator data container')
    directory.mkdir(exist_ok=True)
    if any((directory / name).exists() for name in ('redirect-time','appauth-redirect-time')):
        raise RuntimeError('Expected a fresh simulator data container')

class Handler(BaseHTTPRequestHandler):
    timeout = 5

    def log_message(self, *args):
        pass

    def do_GET(self):
        body = b''
        target = urlsplit(self.path)
        stamp = None
        if self.path in redirects:
            stamp = redirects[self.path]
            self.send_response(302)
            # Match the path-only form used by Google Sign-In 7.1.0.
            # The scheme and the one constant query field belong to this test.
            self.send_header('Location', 'sg.ghostbase.jerktokcapture:/oauth2callback?test=1')
        elif target.path in denials and not target.scheme and not target.netloc:
            # Only the installed simulator application's fixed callback. Never
            # redirect to a supplied URL or print the request or the state.
            params = parse_qs(target.query)
            route = 'sg.ghostbase.jerktokcapture:/oauth2callback'
            if (params.get('redirect_uri') != [route] or
                params.get('client_id') != ['local-test'] or len(params.get('state', [])) != 1):
                print("Local AppAuth request did not match the test configuration", flush=True)
                self.send_error(400)
                return
            stamp = denials[target.path]
            reply = urlencode({'error': 'access_denied', 'state': params['state'][0]})
            self.send_response(302)
            self.send_header('Location', route + '?' + reply)
        elif self.path == '/page':
            self.send_response(200)
            self.send_header('Content-Type', 'text/html')
            body = b'<!doctype html><title>Local test</title>'
        else:
            self.send_response(404)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Connection', 'close')
        self.send_header('Content-Length', str(len(body)))
        if stamp is not None:
            with stamp.open('x') as marker:
                marker.write(str(time()))
        self.end_headers()
        if body:
            self.wfile.write(body)
            print('Local Safari page served', flush=True)
        if self.path in redirects:
            print("Local test redirect served", flush=True)
        elif stamp is not None:
            print("Local AppAuth test denial sent", flush=True)

# WebKit can open a speculative idle connection first. It must not block
# the request used by the other installation's authentication session.
with ThreadingTCPServer(('127.0.0.1', 0), Handler) as server:
    server.daemon_threads = True
    Path(sys.argv[1]).write_text(str(server.server_address[1]))
    server.serve_forever()
PY
loopback=$!
trap 'kill "$loopback" 2>/dev/null || true' EXIT
for n in {1..60}; do
  if test -s "$port_file"; then break; fi
  kill -0 "$loopback"
  sleep 0.5
done
if ! test -s "$port_file"; then
  echo "Loopback server did not start"
  exit 1
fi
echo "Starting web authentication in the second-installed copy"
test "$peer_root" != "$root"
xcrun simctl launch --stdout="$PWD/build/peer.out" --stderr="$PWD/build/peer.err" "$udid" "$peer_id" --routing --port "$(cat "$port_file")"
# Let a cold simulator reach its first active scene. The app still has
# a separate 24-second deadline for receiving the actual callback.
for n in {1..240}; do
  if test -f "$peer_root/returned.txt" || grep -qE 'Fatal error:|Precondition failed|Assertion failed' build/peer.err; then break; fi
  sleep 1
done
if ! test -s "$peer_root/returned.txt" || ! grep -q '^PASS' "$peer_root/returned.txt"; then
  echo "Missing confirmed return to the second-installed copy"
  tail -40 build/peer.err
  exit 1
fi
echo "PASS: iOS returned the path-only callback to the second-installed copy with its path and query intact"
grep -E '^(Test URL|AppAuth fixture|System presentation)' build/peer.err || true
xcrun simctl terminate "$udid" "$peer_id"
echo "Starting the full tests in the first-installed copy"
# Wait for scene activation before testing a stalled main queue. Keep only the
# test process's own console output, with no simulator-wide log collection.
xcrun simctl launch --stdout="$PWD/build/record.out" --stderr="$PWD/build/record.err" "$udid" "$id" --record --port "$(cat "$port_file")"
for n in {1..300}; do
  if test -f "$root/recorded.txt" || grep -qE 'Fatal error:|Precondition failed|Assertion failed' build/record.err; then break; fi
  sleep 1
done
if ! test -s "$root/recorded.txt" || ! grep -q '^PASS' "$root/recorded.txt"; then
  tail -65 build/record.err
  exit 1
fi
if grep -q 'Unbalanced calls to begin/end appearance transitions' build/record.err; then
  echo "UIKit reported an unbalanced appearance transition"
  grep 'Unbalanced calls to begin/end appearance transitions' build/record.err | cut -c 1-300
  exit 1
fi
echo "PASS: iOS returned the path-only callback to the first-installed copy with both installed. The menu yielded to alerts, Safari and late WebKit content."
grep -E '^(Test URL|AppAuth fixture|UIKit:|UIKit focus|System Safari|System presentation)' build/record.err || true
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
