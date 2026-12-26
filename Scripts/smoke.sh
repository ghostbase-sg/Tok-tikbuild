#!/bin/bash
# Simulator-only fixture. Does not read an IPA or require signing credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/build/Smoke.app"
fw="$app/Frameworks/JerkTok.framework"
mkdir -p "$fw" build/previews
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
export SDKROOT="$sdk"
arch="$(uname -m)"
target="$arch-apple-ios15.0-simulator"
cp dist/JerkTok.framework/Info.plist "$fw/Info.plist"
plutil -replace CFBundleSupportedPlatforms.0 -string iPhoneSimulator "$fw/Info.plist"
xcrun --sdk iphonesimulator clang -isysroot "$sdk" -target "$target" -fobjc-arc -c Sources/iOS/Entry.m -o build/EntrySim.o
xcrun --sdk iphonesimulator swiftc -swift-version 5 -parse-as-library -sdk "$sdk" -target "$target" \
  -module-name JerkTok -emit-library -Xlinker -install_name -Xlinker @rpath/JerkTok.framework/JerkTok \
  Sources/Core/*.swift Sources/iOS/*.swift build/EntrySim.o -o "$fw/JerkTok"
xcrun --sdk iphonesimulator swiftc -swift-version 5 -parse-as-library -sdk "$sdk" -target "$target" \
  -module-name Smoke -import-objc-header Sources/iOS/JerkTok.h -F "$app/Frameworks" -framework JerkTok \
  -Xlinker -rpath -Xlinker @executable_path/Frameworks Sources/Core/*.swift Tests/Host.swift -o "$app/Smoke"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Smoke</string>
<key>CFBundleName</key><string>Smoke</string>
<key>CFBundleIdentifier</key><string>sg.ghostbase.JerkTokSmoke</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>48.3.0</string>
<key>CFBundleVersion</key><string>483034</string>
<key>MinimumOSVersion</key><string>15.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
codesign --force --sign - "$fw"
codesign --force --sign - "$app"
unset SDKROOT
xcrun simctl list runtimes
udid="$(xcrun simctl list devices available -j | python3 -c 'import json,sys
entries=json.load(sys.stdin)["devices"]
ios=sorted([k for k in entries if ".iOS-" in k],reverse=True)
print(next((d["udid"] for k in ios for d in entries[k] if d["name"].startswith("iPhone")), ""))')"
if test -z "$udid"; then
  udid="$(xcrun simctl create JerkTokSmoke com.apple.CoreSimulator.SimDeviceType.iPhone-16)"
fi
echo "Testing $udid"
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" "$app"
id=sg.ghostbase.JerkTokSmoke
root="$(xcrun simctl get_app_container "$udid" "$id" data)/Documents"
xcrun simctl launch "$udid" "$id"
for n in {1..60}; do
  if test -f "$root/result.txt"; then
    cat "$root/result.txt"
    echo
    grep -q '^PASS' "$root/result.txt"
    cp "$root/light.png" "$root/dark.png" build/previews/
    exit 0
  fi
  sleep 1
done
echo "Simulator timed out"
exit 1
