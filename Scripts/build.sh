#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build dist/JerkTok.framework
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
target=arm64-apple-ios15.0
xcodebuild -version
xcrun --sdk iphoneos clang -fobjc-arc -isysroot "$sdk" -target "$target" -Oz -c Sources/iOS/Entry.m -o build/Entry.o
SDKROOT="$sdk" xcrun --sdk iphoneos swiftc -swift-version 5 -parse-as-library -O -whole-module-optimization -module-name JerkTok -Xcc -DJT_SWIFT=1 -import-objc-header Sources/iOS/JerkTok.h \
  -target "$target" -sdk "$sdk" -emit-library \
  -Xlinker -install_name -Xlinker @rpath/JerkTok.dylib \
  -Xlinker -current_version -Xlinker 1.0.0 -Xlinker -compatibility_version -Xlinker 1.0 \
  -Xlinker -headerpad_max_install_names -Xlinker -no_adhoc_codesign \
  Sources/Core/*.swift Sources/iOS/*.swift build/Entry.o -o build/JerkTok.dylib
xcrun strip -S -x -o dist/JerkTok.dylib build/JerkTok.dylib
cp dist/JerkTok.dylib dist/JerkTok.framework/JerkTok
xcrun install_name_tool -id @rpath/JerkTok.framework/JerkTok dist/JerkTok.framework/JerkTok
cat > dist/JerkTok.framework/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>JerkTok</string>
<key>CFBundleName</key><string>JerkTok</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleIdentifier</key><string>sg.ghostbase.JerkTok</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>3</string>
<key>MinimumOSVersion</key><string>15.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneOS</string></array>
</dict></plist>
PLIST
mkdir -p dist/JerkTok.framework/Headers dist/JerkTok.framework/Modules
cp Sources/iOS/JerkTok.h dist/JerkTok.framework/Headers/
echo 'framework module JerkTok { umbrella header "JerkTok.h" export * }' > dist/JerkTok.framework/Modules/module.modulemap
plutil -lint dist/JerkTok.framework/Info.plist
for path in JerkTok.dylib JerkTok.framework/JerkTok; do
  binary="dist/$path"
  test "$(xcrun lipo -archs "$binary")" = arm64
  test "$(xcrun otool -D "$binary" | tail -1)" = "@rpath/$path"
  xcrun vtool -show-build "$binary" | tee build/platform.txt
  grep -Eq 'platform IOS$' build/platform.txt
  grep -Eq 'minos 15\.0(\.0)?$' build/platform.txt
  xcrun nm -gU "$binary" > build/exports.txt
  grep '_JerkTokPresent$' build/exports.txt
  xcrun otool -L "$binary"
done
(cd dist && shasum -a 256 JerkTok.dylib JerkTok.framework/JerkTok JerkTok.framework/Info.plist JerkTok.framework/Headers/JerkTok.h JerkTok.framework/Modules/module.modulemap > SHA256SUMS)
