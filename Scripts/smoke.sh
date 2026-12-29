#!/bin/bash
# Render only the actual settings views. Does not read an IPA or require signing credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/build/Capture.app"
mkdir -p "$app" build/previews
xcrun simctl list runtimes
udid="$(xcrun simctl list devices available -j | python3 -c 'import json,sys
entries=json.load(sys.stdin)["devices"]
ios=sorted([k for k in entries if ".iOS-" in k],reverse=True)
devices=[d for k in ios for d in entries[k] if d["name"].startswith("iPhone")]
sizes=("iPhone 14 Pro","iPhone 15 Pro","iPhone 16 Pro","iPhone 17 Pro")
print(next((d["udid"] for name in sizes for d in devices if d["name"]==name),devices[0]["udid"] if devices else ""))')"
if test -z "$udid"; then
  udid="$(xcrun simctl create JerkTokCapture com.apple.CoreSimulator.SimDeviceType.iPhone-16)"
fi
echo "Testing $udid"
# Start the hosted simulator while compiling the screens. Avoid a
# background boot on a developer's personal Mac.
boot=""
if [[ "${GITHUB_ACTIONS:-}" == "true" && "${RUNNER_ENVIRONMENT:-}" == "github-hosted" ]]; then
  xcrun simctl bootstatus "$udid" -b &
  boot=$!
fi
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
xcrun --sdk iphonesimulator swiftc -swift-version 5 -whole-module-optimization -Onone -parse-as-library -sdk "$sdk" -target "$target" \
  -module-name JerkTok -Xcc -DJT_SWIFT=1 -import-objc-header Sources/iOS/JerkTok.h \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker build/Capture.simulated.xcent \
  Sources/Core/*.swift Sources/iOS/*.swift Tests/Capture.swift Tests/Native.swift Tests/CommentLayout.swift \
  Tests/FeedButtonChecks.swift Tests/TabLayout.swift build/EntrySim.o -o "$app/Capture"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Capture</string>
<key>CFBundleName</key><string>Capture</string>
<key>CFBundleIdentifier</key><string>sg.ghostbase.JerkTokCapture</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>5.2</string>
<key>MinimumOSVersion</key><string>15.0</string>
<key>NSPhotoLibraryAddUsageDescription</key><string>Check local media exports in the CI simulator.</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
codesign --force --sign - "$app"
unset SDKROOT
if [[ -n "$boot" ]]; then wait "$boot"; else xcrun simctl bootstatus "$udid" -b; fi
xcrun simctl install "$udid" "$app"
root="$(xcrun simctl get_app_container "$udid" "$id" data)/Documents"
touch build/started
report() {
  for image in "$root"/*.png; do
    if test -f "$image" && test "$image" -nt build/started; then cp "$image" build/previews/; fi
  done
  for stage in ui record recover; do
    for file in "build/$stage.err" "build/$stage.out"; do
      if test -s "$file" && test "$file" -nt build/started; then tail -45 "$file"; fi
    done
  done
}
trap report EXIT

# Keep the independent UI and export checks observable even if the simulator
# fails to start the diagnostic recorder. All stages must still pass.
run_stage() {
  local stage="$1" result="$root/$2" seconds="$3"
  shift 3
  echo "Simulator · $stage"
  xcrun simctl launch --stdout="$PWD/build/$stage.out" --stderr="$PWD/build/$stage.err" "$udid" "$id" "--$stage" "$@"
  while (( seconds > 0 )); do
    if test -s "$result" && test "$result" -nt build/started; then
      cat "$result"
      echo
      grep -q '^PASS' "$result" || return 1
      xcrun simctl terminate "$udid" "$id"
      return 0
    fi
    if test -s "build/$stage.err" && grep -Eq 'Fatal error:|Precondition failed|Assertion failed' "build/$stage.err"; then
      echo "Simulator assertion failed during $stage"
      return 1
    fi
    sleep 1
    seconds=$((seconds - 1))
  done
  echo "Simulator timed out during $stage"
  return 1
}
if [[ "${GITHUB_ACTIONS:-}" == "true" && "${RUNNER_ENVIRONMENT:-}" == "github-hosted" ]]; then
  # Never write test media to a developer's personal simulator.
  xcrun simctl privacy "$udid" grant photos-add "$id"
  run_stage ui result.txt 300 --write-photos
else
  run_stage ui result.txt 300
fi
python3 - "$root" <<'PYTHON'
import os, pathlib, re, sys
source = pathlib.Path('Tests/Capture.swift').read_text().split('private var pages:',1)[1].split('func scene(',1)[0]
names = re.findall(r'\("([A-Za-z0-9]+)",(?:nil|\.[A-Za-z]+),\.(?:light|dark),\.(?:ru|en)\)', source)
if len(names) < 50 or len(names) != len(set(names)):
    raise SystemExit("Expected distinct settings captures")
for name in names:
    p = pathlib.Path(sys.argv[1]) / (name + ".png")
    if p.stat().st_mtime_ns <= os.stat("build/started").st_mtime_ns or p.stat().st_size < 15000:
        raise SystemExit("Stale or incomplete capture: " + name)
    with p.open('rb') as f:
        if f.read(8) != b"\x89PNG\r\n\x1a\n":
            raise SystemExit("Invalid capture: " + name)
print(f"PASS · {len(names)} fresh screen captures")
PYTHON
# Only this isolated process's own console output is inspected.
run_stage record recorded.txt 175
run_stage recover recovered.txt 90
