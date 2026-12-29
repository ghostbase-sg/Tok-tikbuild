#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="${JT_TEST_OUT:-build}"
mkdir -p "$out"
snapshot="$out/core-snapshot"
mkdir -p "$snapshot"
sources=()
for file in Sources/Core/*.swift Tests/MessageDelivery.swift Tests/main.swift; do
    path="$snapshot/$(basename "$file")"
    cp "$file" "$path"
    sources+=("$path")
done
swiftc -swift-version 5 "${sources[@]}" -o "$out/jt-tests"
"$out/jt-tests"
