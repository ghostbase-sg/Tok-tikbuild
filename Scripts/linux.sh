#!/usr/bin/env bash
# Offline iPhoneOS build for a locally provisioned Swift/Clang SDK.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
project="$PWD"
JT="$project/build/arch-ios"
test -f "$JT/toolchain.sha256" || { echo "Run Scripts/bootstrap-linux.sh with your own toolchain first." >&2; exit 2; }
export JT
mode="${1:-build}"
shift || :
job="${JT_WORK:-main}"
[[ "$job" =~ ^[a-zA-Z0-9_-]+$ ]]
work="$JT/work/$job"
mkdir -p "$work"/{home,tmp,cache,logs}
export HOME="$work/home" TMPDIR="$work/tmp" XDG_CACHE_HOME="$work/cache"
export LD_LIBRARY_PATH="$JT/compat"
export PATH="$JT/swift/usr/bin:/usr/bin"
export CLANG_MODULE_CACHE_PATH="$work/cache/clang"
export SDKROOT="$JT/apple/iPhoneOS.sdk"
export JT_WORK="$job" PYTHONDONTWRITEBYTECODE=1
ulimit -c 0
exec 8>"$work/lock"
flock -w 180 8
# A cancelled compiler can leave a PID lock behind. Sandboxed PIDs can
# repeat. This cache belongs solely to the worker holding the flock above.
if [[ "$mode" == test ]]; then
    for link in "$work"/cache/clang/*/*.pcm.lock; do
        if [[ -L "$link" && "$(readlink -m "$link")" == "$work/cache/clang/"* ]]; then
            mv -f -- "$link" "$link.interrupted"
        fi
    done
fi
case "$mode" in
    check)
        clang -target arm64-apple-ios15.0 -isysroot "$SDKROOT" -fobjc-arc -Wall -fsyntax-only Sources/iOS/Entry.m
        flags=(-typecheck -swift-version 5 -parse-as-library -target arm64-apple-ios15.0
            -sdk "$SDKROOT" -resource-dir "$JT/apple/lib/swift" -module-cache-path "$JT/cache/mod"
            -module-name JerkTok -Xcc -DJT_SWIFT=1 -import-objc-header Sources/iOS/JerkTok.h)
        if test -x "$JT/tool/OpenAppleMacrosServer"; then flags+=(-load-plugin-executable "$JT/tool/OpenAppleMacrosServer#SwiftUIMacros"); fi
        if (($#)); then
            # Type-check selected primary files with the real remainder of the module in scope.
            inputs=(Sources/Core/*.swift Sources/iOS/*.swift)
            native=(Tests/Native.swift Tests/CommentLayout.swift Tests/FeedButtonChecks.swift Tests/TabLayout.swift)
            version="$(python3 -B -c 'import json,sys; print(json.load(open(sys.argv[1]))["Version"])' "$SDKROOT/SDKSettings.json")"
            flags+=(-enable-objc-interop -target-sdk-version "$version" -target-sdk-name "iphoneos$version"
                    -in-process-plugin-server-path "$JT/swift/usr/lib/swift/host/libSwiftInProcPluginServer.so"
                    -plugin-path "$JT/swift/usr/lib/swift/host/plugins" -no-auto-bridging-header-chaining)
            for primary in "$@"; do
                [[ -f "$primary" ]]
                others=()
                for path in "${inputs[@]}"; do if [[ "$path" != "$primary" ]]; then others+=("$path"); fi; done
                if [[ "$primary" == Tests/* ]]; then
                    found=0
                    for path in "${native[@]}"; do
                        if [[ "$path" == "$primary" ]]; then found=1; else others+=("$path"); fi
                    done
                    ((found)) || { echo "Unknown UIKit test file: $primary" >&2; exit 2; }
                else
                    [[ "$primary" == Sources/*/*.swift ]]
                fi
                swiftc -frontend "${flags[@]}" -primary-file "$primary" "${others[@]}"
            done
        else
            swiftc "${flags[@]}" -whole-module-optimization Sources/Core/*.swift Sources/iOS/*.swift
        fi
        ;;
    test) unset SDKROOT; export JT_TEST_OUT="$work/tests"; exec bash Scripts/test.sh ;;
    build|quick-ipa|release|ipa|verify) exec python3 -B Scripts/arch.py "$mode" "$@" ;;
    *) echo "Use check [Sources/...swift], test, build, quick-ipa [base.ipa], release, ipa [base.ipa], or verify [base.ipa]" >&2; exit 2 ;;
esac
