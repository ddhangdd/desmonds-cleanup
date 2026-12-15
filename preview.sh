#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
sources=()
for file in Sources/*.swift; do
    if [[ "$file" != "Sources/DesmondCleanupApp.swift" ]]; then sources+=("$file"); fi
done
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx15.0" "${sources[@]}" Tests/Preview.swift -o .build/Preview
.build/Preview
