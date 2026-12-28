#!/usr/bin/env bash
# Copy only tool inputs into an independent, ignored workspace. No upstream
# build command, source tree, Bazel output base or precompiled module is reused.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
if [[ $# != 5 ]]; then
    echo "Usage: $0 linux-swift-root developer-directory darwin-tools-bin support-libraries output-root" >&2
    exit 2
fi
compiler="$(realpath -e "$1")"
developer="$(realpath -e "$2")"
darwin="$(realpath -e "$3")"
compat="$(realpath -e "$4")"
root="$(realpath -m "$5")"
[[ "$root" == "$PWD/build/"* && ! -e "$root" && ! -L "$root" ]]
sdk="$developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk"
lib="$developer/Toolchains/XcodeDefault.xctoolchain/usr/lib"
[[ -x "$compiler/usr/bin/swiftc" && -x "$compiler/usr/bin/clang" && -f "$sdk/SDKSettings.json" ]]
[[ -d "$lib/swift/iphoneos" && -x "$darwin/ld64.lld" ]]
mkdir -p "$root"/{tool,swift,compat,apple/lib/swift,cache,tmp,home}
# CoW shares disk blocks only. Never hard-link mutable files to another project.
copy_input() { cp -a --reflink=auto -- "$1" "$2"; }
copy_input "$compiler/usr" "$root/swift/"
copy_input "$sdk" "$root/apple/"
copy_input "$lib/clang" "$root/apple/lib/"
for dir in iphoneos clang apinotes swiftToCxx; do
    if [[ -e "$lib/swift/$dir" ]]; then copy_input "$lib/swift/$dir" "$root/apple/lib/swift/"; fi
done
copy_input "$compat/." "$root/compat/"
copy_input "$(realpath -e "$darwin/ld64.lld")" "$root/tool/ld64.lld"
# Multicall LLVM tool selection depends on argv[0].
if [[ -x "$darwin/OpenAppleMacrosServer" ]]; then copy_input "$darwin/OpenAppleMacrosServer" "$root/tool/"; fi
python3 -B - "$root" <<'PY'
from pathlib import Path
import json,sys
root=Path(sys.argv[1]).resolve()
for f in root.rglob("*"):
    if f.is_symlink() and not f.resolve().is_relative_to(root):
        raise SystemExit(f"uncontained link {f.relative_to(root)}")
sdk=json.loads((root/"apple/iPhoneOS.sdk/SDKSettings.json").read_text())
assert sdk["CanonicalName"].startswith("iphoneos")
print("Device SDK",sdk["Version"])
PY
cd "$root"
export HOME="$root/home" TMPDIR="$root/tmp" XDG_CACHE_HOME="$root/cache"
export LD_LIBRARY_PATH="$root/compat"
swift/usr/bin/swiftc -version
swift/usr/bin/clang --version | head -n 1
tool/ld64.lld --version
sha256sum swift/usr/bin/{swift-driver,swift-frontend,clang} tool/* apple/iPhoneOS.sdk/SDKSettings.json > toolchain.sha256
echo "Prepared $root"
