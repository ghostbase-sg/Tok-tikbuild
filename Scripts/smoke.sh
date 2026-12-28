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
xcrun --sdk iphonesimulator swiftc -swift-version 5 -parse-as-library -sdk "$sdk" -target "$target" \
  -module-name JerkTok -Xcc -DJT_SWIFT=1 -import-objc-header Sources/iOS/JerkTok.h \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker build/Capture.simulated.xcent \
  Sources/Core/*.swift Sources/iOS/*.swift Tests/Capture.swift Tests/Native.swift build/EntrySim.o -o "$app/Capture"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Capture</string>
<key>CFBundleName</key><string>Capture</string>
<key>CFBundleIdentifier</key><string>sg.ghostbase.JerkTokCapture</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>5</string>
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
devices=[d for k in ios for d in entries[k] if d["name"].startswith("iPhone")]
sizes=("iPhone 14 Pro","iPhone 15 Pro","iPhone 16 Pro","iPhone 17 Pro")
print(next((d["udid"] for name in sizes for d in devices if d["name"]==name),devices[0]["udid"] if devices else ""))')"
if test -z "$udid"; then
  udid="$(xcrun simctl create JerkTokCapture com.apple.CoreSimulator.SimDeviceType.iPhone-16)"
fi
echo "Testing $udid"
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" "$app"
root="$(xcrun simctl get_app_container "$udid" "$id" data)/Documents"
report() {
  for image in "$root"/*.png; do
    test ! -f "$image" || cp "$image" build/previews/
  done
  for file in build/record.err build/recover.err build/recover.out; do
    test ! -s "$file" || tail -55 "$file"
  done
}
trap report EXIT
# Wait for scene activation before testing a stalled main queue. Keep only the
# test process's own console output, with no simulator-wide log collection.
xcrun simctl launch --stdout="$PWD/build/record.out" --stderr="$PWD/build/record.err" "$udid" "$id" --record
for n in {1..125}; do
  if test -f "$root/recorded.txt"; then break; fi
  sleep 1
done
if ! grep -q '^PASS' "$root/recorded.txt"; then
  tail -30 build/record.err
  exit 1
fi
xcrun simctl terminate "$udid" "$id"
xcrun simctl launch --stdout="$PWD/build/recover.out" --stderr="$PWD/build/recover.err" "$udid" "$id" --recover
for n in {1..210}; do
  if test -f "$root/result.txt"; then
    cat "$root/result.txt"
    echo
    grep -q '^PASS' "$root/result.txt"
    for name in light dark privacy messages player downloads downloadsEN comments overlays appearance confirmation feed preferences \
                firstDownload firstDownloadEN quickDownload audioOnly compact compactDownloads largeText largeDownloads; do
      test -s "$root/$name.png"
    done
    exit 0
  fi
  sleep 1
done
echo "Simulator timed out"
tail -30 build/recover.err
exit 1
